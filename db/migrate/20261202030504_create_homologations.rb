class CreateHomologations < ActiveRecord::Migration[8.1]
  def change
    create_table :homologations do |t|
      t.string :supplier_erp_vendor_id, null: false
      t.string :certificate_number
      t.date :certificate_date, null: false
      t.date :expiration_date, null: false
      t.string :certification_office, default: "BV", null: false
      t.string :homologation_type, null: false
      t.text :notes
      t.string :source_system, null: false
      t.datetime :last_synced_at

      t.timestamps
    end

    add_index :homologations, :supplier_erp_vendor_id
    add_index :homologations, :expiration_date
    add_index :homologations, %i[supplier_erp_vendor_id certificate_date],
              order: { certificate_date: :desc }, name: "idx_homologations_supplier_date"
    add_index :homologations,
              %i[source_system supplier_erp_vendor_id certification_office certificate_number],
              unique: true,
              where: "certificate_number IS NOT NULL AND certificate_number <> ''",
              name: "idx_homologations_external_certificate"
    add_check_constraint :homologations, "expiration_date >= certificate_date",
                         name: "homologations_valid_date_range"
  end
end
