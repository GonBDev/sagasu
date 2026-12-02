require "test_helper"

class SupplierComparisonPresenterTest < ActiveSupport::TestCase
  setup do
    @buyer = User.create!(email: "comparison-presenter@example.test", password: "test-password")
    @buyer.user_roles.create!(role: :buyer)
    @project = @buyer.projects.create!(title: "Comparison data")
    @group = @project.item_groups.create!(title: "Electrical")
    @project.items.create!(item_group: @group, description: "Power cable", erp_material: "MAT-CABLE",
                           quantity: 1, unit_of_measure: "M")
  end

  test "presents supported comparison data and reliable historical price" do
    supplier = Supplier.create!(name: "Complete supplier", active: true, erp_vendor_id: "ERP-COMPLETE",
                                city: "Lima", country_code: "PE", category: "Electrical",
                                business_activity: "Cable manufacturing", size: :mid, tags: %w[cable copper])
    entry = @group.group_suppliers.create!(supplier: supplier, source: :ai, ai_suggested: true,
                                           ai_reason: "Matches the requested cable category.")
    peer = Supplier.create!(name: "Comparable peer", active: true, erp_vendor_id: "ERP-PEER")
    @group.group_suppliers.create!(supplier: peer, source: :search)
    PurchaseHistory.create!(po_order: "PO-COMPARE", po_position: "10", supplier_erp_vendor_id: "ERP-COMPLETE",
                            purchase_date: Date.new(2026, 11, 1), erp_material: "MAT-CABLE", description: "Cable",
                            quantity: 20, unit_price: 250, price_unit: 10, currency: "USD",
                            unit_of_measure: "M", status: :delivered, source_system: "SAP")
    PurchaseHistory.create!(po_order: "PO-PEER", po_position: "10", supplier_erp_vendor_id: "ERP-PEER",
                            purchase_date: Date.new(2026, 10, 1), erp_material: "MAT-CABLE", description: "Cable",
                            quantity: 20, unit_price: 300, price_unit: 10, currency: "EUR",
                            unit_of_measure: "M", status: :purchased, source_system: "SAP")
    Homologation.create!(supplier_erp_vendor_id: "ERP-COMPLETE", certificate_number: "CERT-COMPARE",
                         certificate_date: 1.year.ago.to_date, expiration_date: 1.year.from_now.to_date,
                         certification_office: "BV", homologation_type: :full_goods, source_system: "PORTAL")
    Review.create!(user: @buyer, supplier: supplier, project: @project, rating: 4, comment: "Reliable",
                   visibility: :project, status: :verified)

    presenter = SupplierComparisonPresenter.new(@group, user: @buyer)
    column = presenter.columns.find { |candidate| candidate.entry == entry }

    assert_equal entry, column.entry
    assert_equal "Lima, PE", column.location
    assert_equal "AI suggestion", column.origin
    assert_equal "Matches the requested cable category.", column.rationale
    assert_equal "Mid", column.supplier_size
    assert_equal %w[cable copper], column.capabilities
    summary = column.homologation_summaries.sole
    assert_equal "Full-Goods", summary.label
    assert_equal :valid, summary.state
    assert_match(/1 verified review/, column.review_summary)
    assert_match(%r{4.0/5 average from 1 rated verified review}, column.review_summary)
    assert_match(/1 relevant PO position/, column.purchase_summary)
    assert_equal "MAT-CABLE", presenter.price_benchmark.erp_material
    assert_equal "Power cable", presenter.price_benchmark.description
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
    assert_empty column.homologation_summaries
    assert column.homologations_linkable?
    assert_nil column.purchase_summary
    assert_nil column.historical_price
  end

  test "uses authorized AI-cited purchases as relevant history without treating related material prices as exact" do
    supplier = Supplier.create!(name: "Related history supplier", active: true,
                                erp_vendor_id: "ERP-RELATED-HISTORY")
    cited_purchase = PurchaseHistory.create!(
      po_order: "PO-RELATED", po_position: "10", supplier_erp_vendor_id: supplier.erp_vendor_id,
      purchase_date: Date.new(2026, 10, 1), erp_material: "RELATED-FINISH", description: "Related finish",
      quantity: 20, unit_price: 250, price_unit: 10, currency: "USD", unit_of_measure: "M",
      status: :delivered, source_system: "SAP"
    )
    ai_run = AiRun.create!(
      project: @project, user: @buyer, kind: :supplier_suggestion, status: "completed",
      output: [{ supplier_id: supplier.id, reason: "Related purchasing evidence.",
                 purchase_history_ids: [cited_purchase.id], homologation_ids: [], review_ids: [],
                 limitations: [] }].to_json
    )
    @group.group_suppliers.create!(supplier: supplier, source: :ai, ai_suggested: true,
                                   ai_reason: "Related purchasing evidence.", ai_run: ai_run)

    column = SupplierComparisonPresenter.new(@group, user: @buyer).columns.sole

    assert_equal [cited_purchase], column.purchases
    assert_match(/1 relevant PO position/, column.purchase_summary)
    assert_nil column.historical_price,
               "a cited related-material purchase must not become an exact historical unit price"
  end

  test "counts verified unrated unverified and disputed observations separately" do
    supplier = Supplier.create!(name: "Observed supplier", erp_vendor_id: "ERP-OBSERVED")
    @group.group_suppliers.create!(supplier:, source: :search)
    2.times do |index|
      Review.create!(user: @buyer, supplier:, comment: "Verified note #{index}", status: :verified)
    end
    Review.create!(user: @buyer, supplier:, comment: "Rated note", status: :verified, rating: 5)
    Review.create!(user: @buyer, supplier:, comment: "Unverified note", status: :unverified)
    Review.create!(user: @buyer, supplier:, comment: "Disputed note", status: :disputed)

    summary = SupplierComparisonPresenter.new(@group, user: @buyer).columns.sole.review_summary

    assert_match(/3 verified reviews/, summary)
    assert_match(%r{5.0/5 average from 1 rated verified review}, summary)
    assert_match(/1 unverified review/, summary)
    assert_match(/1 disputed review/, summary)
  end

  test "keeps the latest record for every homologation scope and distinguishes restricted access" do
    supplier = Supplier.create!(name: "Multi-scope supplier", erp_vendor_id: "ERP-MULTI-SCOPE")
    @group.group_suppliers.create!(supplier:, source: :search)
    old_goods = certificate_for(supplier, :full_goods, "OLD-GOODS", 2.years.ago.to_date, 1.year.ago.to_date)
    new_goods = certificate_for(supplier, :full_goods, "NEW-GOODS", 1.year.ago.to_date, 1.year.from_now.to_date)
    services = certificate_for(supplier, :full_services_general, "GENERAL", 2.years.ago.to_date,
                               1.month.ago.to_date)

    column = SupplierComparisonPresenter.new(@group, user: @buyer).columns.sole

    assert_equal [new_goods, services], column.homologation_summaries.map(&:record)
    assert_not_includes column.homologation_summaries.map(&:record), old_goods
    assert_equal %i[valid expired], column.homologation_summaries.map(&:state)

    base = User.create!(email: "comparison-restricted@example.test", password: "test-password")
    base.user_roles.create!(role: :base)
    restricted = SupplierComparisonPresenter.new(@group, user: base).columns.sole
    assert_not restricted.homologations_linkable?
    assert_empty restricted.homologation_summaries
    assert_not restricted.prices_visible?
  end

  test "uses a deterministic shared committed material benchmark without cross-material fallback" do
    @project.items.create!(item_group: @group, description: "Control enclosure", erp_material: "MAT-OTHER",
                           quantity: 1, unit_of_measure: "EA")
    first = comparison_supplier("First", "ERP-FIRST")
    second = comparison_supplier("Second", "ERP-SECOND")
    other_only = comparison_supplier("Other only", "ERP-OTHER")

    purchase_for(first, "FIRST-OLD", "MAT-CABLE", "M", :purchased, 40, "JPY", 2.months.ago.to_date)
    purchase_for(first, "FIRST-DRAFT", "MAT-CABLE", "M", :draft, 1, "JPY", Date.current)
    purchase_for(first, "FIRST-OTHER", "MAT-OTHER", "EA", :delivered, 5, "JPY", Date.current)
    purchase_for(second, "SECOND", "MAT-CABLE", "M", :delivered, 35, "USD", 1.month.ago.to_date)
    purchase_for(other_only, "OTHER", "MAT-OTHER", "EA", :delivered, 4, "JPY", Date.current)
    purchase_for(other_only, "WRONG-UOM", "MAT-CABLE", "EA", :delivered, 2, "JPY", Date.current)

    presenter = SupplierComparisonPresenter.new(@group, user: @buyer)
    columns = presenter.columns.index_by(&:supplier)

    assert_equal "MAT-CABLE", presenter.price_benchmark.erp_material
    assert_equal BigDecimal("40"), columns.fetch(first).historical_price.amount
    assert_equal "JPY", columns.fetch(first).historical_price.currency
    assert_equal BigDecimal("35"), columns.fetch(second).historical_price.amount
    assert_equal "USD", columns.fetch(second).historical_price.currency
    assert_nil columns.fetch(other_only).historical_price
  end

  private

  def comparison_supplier(name, erp_vendor_id)
    supplier = Supplier.create!(name:, erp_vendor_id:)
    @group.group_suppliers.create!(supplier:, source: :search)
    supplier
  end

  def purchase_for(supplier, order, material, unit, status, unit_price, currency, date)
    PurchaseHistory.create!(po_order: order, po_position: "10", supplier_erp_vendor_id: supplier.erp_vendor_id,
                            purchase_date: date, erp_material: material, description: material,
                            quantity: 1, unit_price:, price_unit: 1, currency:, unit_of_measure: unit,
                            status:, source_system: "SAP")
  end

  def certificate_for(supplier, type, number, starts_on, expires_on)
    Homologation.create!(supplier_erp_vendor_id: supplier.erp_vendor_id, certificate_number: number,
                         certificate_date: starts_on, expiration_date: expires_on, certification_office: "BV",
                         homologation_type: type, source_system: "PORTAL")
  end
end
