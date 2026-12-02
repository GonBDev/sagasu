class CreatePurchaseHistories < ActiveRecord::Migration[8.1]
  def change
    create_table :purchase_histories do |t|
      t.string :po_order, null: false
      t.string :po_position, null: false
      t.string :supplier_erp_vendor_id, null: false
      t.string :buyer
      t.date :purchase_date
      t.string :erp_material
      t.text :description, null: false
      t.string :unit_of_measure
      t.decimal :quantity, precision: 18, scale: 6
      t.string :currency
      t.decimal :unit_price, precision: 20, scale: 6
      t.decimal :price_unit, precision: 18, scale: 6, default: 1, null: false
      t.decimal :subtotal, precision: 20, scale: 4
      t.string :status, null: false
      t.string :source_system, default: "SAP", null: false
      t.datetime :last_synced_at

      t.timestamps
    end

    add_index :purchase_histories, %i[source_system po_order po_position],
              unique: true, name: "idx_purchase_histories_external_position"
    add_index :purchase_histories, :supplier_erp_vendor_id
    add_index :purchase_histories, %i[supplier_erp_vendor_id purchase_date],
              order: { purchase_date: :desc }, name: "idx_purchase_histories_supplier_date"
    add_index :purchase_histories, :erp_material
    add_check_constraint :purchase_histories, "price_unit > 0", name: "purchase_histories_positive_price_unit"
  end
end
