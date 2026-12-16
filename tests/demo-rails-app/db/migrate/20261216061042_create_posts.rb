class CreatePosts < ActiveRecord::Migration[8.1]
  def change
    create_table :posts do |t|
      t.string :author, null: false
      t.string :visibility, null: false, default: "private"
      t.boolean :trashed, null: false, default: false
      t.string :body, null: false
      t.string :memo, null: false
    end
  end
end
