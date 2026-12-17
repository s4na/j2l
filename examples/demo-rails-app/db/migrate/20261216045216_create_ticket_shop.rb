class CreateTicketShop < ActiveRecord::Migration[8.1]
  def change
    create_table :inventory do |t|
      t.integer :stock, null: false
      t.check_constraint "id = 1 AND stock BETWEEN 0 AND 3"
    end
    reversible do |dir|
      dir.up { execute "INSERT INTO inventory (id, stock) VALUES (1, 3)" }
    end
    create_table :orders, id: :string do |t|
      t.integer :qty, null: false
      t.boolean :cancelled, null: false, default: false
      t.check_constraint "qty > 0"
    end
  end
end
