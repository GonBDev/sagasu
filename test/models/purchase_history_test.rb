require "test_helper"

class PurchaseHistoryTest < ActiveSupport::TestCase
  setup { @supplier = Supplier.create!(name: "Historical supplier", erp_vendor_id: "00001234") }

  test "requires external identifiers description status and a positive price unit" do
    history = PurchaseHistory.new
    assert_not history.valid?
    %i[po_order po_position supplier_erp_vendor_id description].each do |field|
      assert_includes history.errors[field], "can't be blank"
    end
    assert_includes history.errors[:status], "is not included in the list"

    history.assign_attributes(valid_attributes(price_unit: 0))
    assert_not history.valid?
    assert_includes history.errors[:price_unit], "must be greater than 0"
  end

  test "uses import-safe defaults" do
    history = PurchaseHistory.new
    assert_equal "SAP", history.source_system
    assert_equal BigDecimal("1"), history.price_unit
  end

  test "enforces external position uniqueness and valid statuses" do
    PurchaseHistory.create!(valid_attributes)
    duplicate = PurchaseHistory.new(valid_attributes)
    invalid_status = PurchaseHistory.new(valid_attributes(po_position: "00020", status: "cancelled"))
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:po_position], "has already been taken"
    assert_not invalid_status.valid?
    assert_includes invalid_status.errors[:status], "is not included in the list"
  end

  test "preserves decimal precision imported subtotal and leading zeros" do
    history = PurchaseHistory.create!(
      valid_attributes(quantity: "123456789012.123456", unit_price: "98765432101234.123456",
                       price_unit: "1000.000000", subtotal: "42.1234")
    ).reload

    assert_equal "00001234", history.supplier_erp_vendor_id
    assert_equal BigDecimal("123456789012.123456"), history.quantity
    assert_equal BigDecimal("98765432101234.123456"), history.unit_price
    assert_equal BigDecimal("42.1234"), history.subtotal
    assert_not_equal history.subtotal, history.indicative_subtotal
  end

  test "associates by ERP vendor ID while allowing unknown suppliers" do
    matched = PurchaseHistory.create!(valid_attributes)
    unknown = PurchaseHistory.create!(valid_attributes(po_position: "00020", supplier_erp_vendor_id: "00009999"))
    assert_equal @supplier, matched.supplier
    assert_nil unknown.supplier
    assert_equal [matched], @supplier.purchase_histories.to_a
  end

  test "supplier without an ERP vendor ID cannot match external history" do
    supplier_without_erp = Supplier.create!(name: "Local-only supplier")
    PurchaseHistory.create!(valid_attributes(supplier_erp_vendor_id: "00009998"))

    assert_empty supplier_without_erp.purchase_histories
    assert_empty supplier_without_erp.homologations
  end

  test "orders history and does not cascade on supplier deletion" do
    older = PurchaseHistory.create!(valid_attributes(purchase_date: Date.new(2025, 1, 1)))
    newer = PurchaseHistory.create!(valid_attributes(po_position: "00020", purchase_date: Date.new(2026, 1, 1)))
    assert_equal [newer, older], @supplier.purchase_histories.recent_first.to_a
    assert_equal newer, @supplier.most_recent_purchase

    @supplier.destroy!
    assert PurchaseHistory.exists?(older.id)
    assert_nil older.reload.supplier
  end

  test "accepts external currencies units corrections and optional material codes" do
    history = PurchaseHistory.create!(
      valid_attributes(currency: "XTS", unit_of_measure: "EXT-UNIT", quantity: "-2.500000",
                       unit_price: "-10.000000", subtotal: "-25.0000", erp_material: nil)
    )
    assert_equal "XTS", history.currency
    assert_equal "EXT-UNIT", history.unit_of_measure
    assert_predicate history.quantity, :negative?
  end

  private

  def valid_attributes(overrides = {})
    {
      po_order: "4500000001", po_position: "00010", supplier_erp_vendor_id: @supplier.erp_vendor_id,
      buyer: "JP-BUYER-01", purchase_date: Date.new(2026, 1, 15), erp_material: "MAT-001",
      description: "Structural steel", unit_of_measure: "KG", quantity: "100.000000",
      currency: "JPY", unit_price: "250.000000", price_unit: "1.000000",
      subtotal: "25000.0000", status: "delivered", source_system: "SAP"
    }.merge(overrides)
  end
end
