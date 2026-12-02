require "test_helper"

class SupplierComparisonPresenterTest < ActiveSupport::TestCase
  setup do
    @buyer = User.create!(email: "comparison-presenter@example.test", password: "test-password")
    @buyer.user_roles.create!(role: :buyer)
    @project = @buyer.projects.create!(title: "Comparison data")
    @group = @project.item_groups.create!(title: "Electrical")
    @project.items.create!(item_group: @group, description: "Power cable", erp_material: "MAT-CABLE",
                           quantity: 1, unit_of_measure: "EA")
  end

  test "presents supported comparison data and reliable historical price" do
    supplier = Supplier.create!(name: "Complete supplier", active: true, erp_vendor_id: "ERP-COMPLETE",
                                city: "Lima", country_code: "PE", category: "Electrical",
                                business_activity: "Cable manufacturing", size: :mid, tags: %w[cable copper])
    entry = @group.group_suppliers.create!(supplier: supplier, source: :ai, ai_suggested: true,
                                           ai_reason: "Matches the requested cable category.")
    PurchaseHistory.create!(po_order: "PO-COMPARE", po_position: "10", supplier_erp_vendor_id: "ERP-COMPLETE",
                            purchase_date: Date.new(2026, 11, 1), erp_material: "MAT-CABLE", description: "Cable",
                            quantity: 20, unit_price: 250, price_unit: 10, currency: "USD",
                            unit_of_measure: "M", status: :delivered, source_system: "SAP")
    Homologation.create!(supplier_erp_vendor_id: "ERP-COMPLETE", certificate_number: "CERT-COMPARE",
                         certificate_date: 1.year.ago.to_date, expiration_date: 1.year.from_now.to_date,
                         certification_office: "BV", homologation_type: :goods, source_system: "PORTAL")
    Review.create!(user: @buyer, supplier: supplier, project: @project, rating: 4, comment: "Reliable",
                   visibility: :project, status: :verified)

    column = SupplierComparisonPresenter.new(@group, user: @buyer).columns.sole

    assert_equal entry, column.entry
    assert_equal "Lima, PE", column.location
    assert_equal "AI suggestion", column.origin
    assert_equal "Matches the requested cable category.", column.rationale
    assert_equal "Mid", column.supplier_size
    assert_equal %w[cable copper], column.capabilities
    assert_match(/BV · Goods · Valid/, column.homologation_summary)
    assert_equal :valid, column.homologation_state
    assert_match(%r{4.0/5 from 1 verified review}, column.review_summary)
    assert_match(/1 relevant PO position/, column.purchase_summary)
    assert_equal BigDecimal("25"), column.historical_price.amount
    assert_equal "USD", column.historical_price.currency
  end

  test "missing and irrelevant historical data remain unavailable" do
    supplier = Supplier.create!(name: "Sparse supplier", erp_vendor_id: "ERP-SPARSE")
    @group.group_suppliers.create!(supplier: supplier, source: :search)
    PurchaseHistory.create!(po_order: "PO-OTHER", po_position: "10", supplier_erp_vendor_id: "ERP-SPARSE",
                            purchase_date: Date.current, erp_material: "OTHER", description: "Other material",
                            unit_price: 1, price_unit: 1, currency: "USD", unit_of_measure: "EA",
                            status: :delivered, source_system: "SAP")

    column = SupplierComparisonPresenter.new(@group, user: @buyer).columns.sole

    assert_nil column.location
    assert_equal "To confirm", column.active_status
    assert_nil column.review_summary
    assert_nil column.homologation_summary
    assert_equal :missing, column.homologation_state
    assert_nil column.purchase_summary
    assert_nil column.historical_price
  end
end
