class CreateReferenceLists < ActiveRecord::Migration[8.1]
  def change
    create_table :reference_lists do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.text :description

      t.timestamps
    end

    add_index :reference_lists, :code, unique: true
  end
end
