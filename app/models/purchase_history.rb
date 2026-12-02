class PurchaseHistory < ApplicationRecord
  belongs_to :supplier,
             primary_key: :erp_vendor_id,
             foreign_key: :supplier_erp_vendor_id,
             optional: true

  enum :status, {
    draft: "draft",
    in_approval: "in_approval",
    purchased: "purchased",
    delivered: "delivered"
  }, validate: true

  normalizes :po_order, :po_position, :supplier_erp_vendor_id, :source_system,
             with: ->(value) { value.strip }

  validates :po_order, :po_position, :supplier_erp_vendor_id, :description, :source_system, presence: true
  validates :po_position, uniqueness: { scope: %i[source_system po_order] }
  validates :price_unit, numericality: { greater_than: 0 }

  scope :recent_first, -> { order(purchase_date: :desc, po_order: :desc, po_position: :asc) }
  scope :for_material, ->(code) { where(erp_material: code) }

  def indicative_subtotal
    return if quantity.nil? || unit_price.nil? || price_unit.nil?

    quantity * unit_price / price_unit
  end
end
