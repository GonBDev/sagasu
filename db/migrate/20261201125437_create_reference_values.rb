class CreateReferenceValues < ActiveRecord::Migration[8.1]
  def change
    create_table :reference_values do |t|
      t.references :reference_list,
                   null: false,
                   foreign_key: true

      t.string :code, null: false
      t.string :label, null: false
      t.boolean :active, null: false, default: true
      t.integer :position, null: false, default: 0
      t.jsonb :metadata, null: false, default: {}

      t.timestamps
    end

    add_index :reference_values,
              [:reference_list_id, :code],
              unique: true

    add_check_constraint :reference_values,
                         "position >= 0",
                         name: "reference_values_position_non_negative"
  end
end
