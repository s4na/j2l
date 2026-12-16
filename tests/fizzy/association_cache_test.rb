require "test_helper"

class JplAssociationCacheTest < ActiveSupport::TestCase
  test "triage deletes a row but leaves its destroyed object on the card until reload" do
    actor = users(:kevin)
    Current.account = actor.account
    Current.user = actor
    card = cards(:logo)
    checked = 0

    [
      [:postpone, :not_now, Card::NotNow, :postponed?],
      [:close, :closure, Closure, :closed?]
    ].each do |create, name, model, predicate|
      # A SQL query independent of both the association and the query cache.
      row_ids = -> { model.uncached { model.where(card_id: card.id).pluck(:id) } }

      ActiveRecord::Base.transaction(requires_new: true) do
        card.reload
        assert_empty row_ids.call
        card.public_send(create)
        stored = row_ids.call
        assert_equal 1, stored.size
        created = card.association(name)
        assert created.loaded?
        assert created.target.persisted?
        assert_equal stored.first, created.target.id

        card.reload
        assert_not card.association(name).loaded?
        ActiveRecord::Base.transaction(requires_new: true) do
          card.send_back_to_triage(skip_event: true)

          # Inspect the association before calling any predicate that could load it.
          cache = card.association(name)
          assert cache.loaded?
          assert cache.target.present?
          assert_equal stored.first, cache.target.id
          assert cache.target.destroyed?
          assert_empty row_ids.call
          assert_equal true, card.public_send(predicate)

          card.reload
          assert_not card.association(name).loaded?
          assert_equal false, card.public_send(predicate)
          assert_nil card.association(name).target
          assert_empty row_ids.call
          checked += 1
          raise ActiveRecord::Rollback
        end

        assert_equal stored, row_ids.call
        assert_equal true, card.reload.public_send(predicate)
        raise ActiveRecord::Rollback
      end
      assert_empty row_ids.call
    end

    assert_equal 2, checked
    puts "JPL_CACHE associations=#{checked}"
  end
end
