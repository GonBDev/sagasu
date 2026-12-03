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
    assert_equal "4.0/5 from 1 rated verified review", column.review_summary
    assert_match(/1 relevant PO position/, column.purchase_summary)
    benchmark = presenter.price_benchmarks.sole
    price = column.historical_price_for(benchmark)
    assert_equal "MAT-CABLE", benchmark.erp_material
    assert_equal "Power cable", benchmark.description
    assert_equal BigDecimal("25"), price.amount
    assert_equal "USD", price.currency
    assert_equal Date.new(2026, 11, 1), price.purchase_date
    assert_equal "PO-COMPARE", price.record.po_order
  end

  test "missing and irrelevant historical data remain unavailable" do
    supplier = Supplier.create!(name: "Sparse supplier", erp_vendor_id: "ERP-SPARSE")
    @group.group_suppliers.create!(supplier: supplier, source: :search)
    PurchaseHistory.create!(po_order: "PO-OTHER", po_position: "10", supplier_erp_vendor_id: "ERP-SPARSE",
                            purchase_date: Date.current, erp_material: "OTHER", description: "Other material",
                            unit_price: 1, price_unit: 1, currency: "USD", unit_of_measure: "EA",
                            status: :delivered, source_system: "SAP")

    presenter = SupplierComparisonPresenter.new(@group, user: @buyer)
    column = presenter.columns.sole

    assert_nil column.location
    assert_nil column.review_summary
    assert_empty column.homologation_summaries
    assert column.homologations_linkable?
    assert_nil column.purchase_summary
    assert_empty presenter.price_benchmarks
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

    presenter = SupplierComparisonPresenter.new(@group, user: @buyer)
    column = presenter.columns.sole

    assert_equal [cited_purchase], column.purchases
    assert_match(/1 relevant PO position/, column.purchase_summary)
    assert_empty presenter.price_benchmarks,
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

    column = SupplierComparisonPresenter.new(@group, user: @buyer).columns.sole
    summary = column.review_summary

    assert_match(%r{5.0/5 from 1 rated verified review}, summary)
    assert_match(/3 verified reviews total/, summary)
    assert_match(/1 unverified review/, summary)
    assert_match(/1 disputed review/, summary)
    assert_equal 5, column.review_count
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
    restricted_presenter = SupplierComparisonPresenter.new(@group, user: base)
    restricted = restricted_presenter.columns.sole
    assert_not restricted.homologations_linkable?
    assert_empty restricted.homologation_summaries
    assert_not restricted.prices_visible?
    assert_empty restricted_presenter.price_benchmarks
  end

  test "presents every exact benchmark with deterministic supplier prices and no cross-material fallback" do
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

    benchmark_identities = presenter.price_benchmarks.map do |benchmark|
      [benchmark.erp_material, benchmark.unit_of_measure]
    end
    assert_equal [%w[MAT-CABLE M], %w[MAT-OTHER EA]], benchmark_identities
    cable, enclosure = presenter.price_benchmarks
    first_price = columns.fetch(first).historical_price_for(cable)
    second_price = columns.fetch(second).historical_price_for(cable)
    other_price = columns.fetch(other_only).historical_price_for(enclosure)

    assert_equal BigDecimal("40"), first_price.amount
    assert_equal "JPY", first_price.currency
    assert_equal BigDecimal("35"), second_price.amount
    assert_equal "USD", second_price.currency
    assert_nil columns.fetch(other_only).historical_price_for(cable)
    assert_equal BigDecimal("4"), other_price.amount
    assert_equal 2, columns.fetch(first).historical_price_count(presenter.price_benchmarks)
    assert_equal 1, columns.fetch(second).historical_price_count(presenter.price_benchmarks)
    assert_equal 1, columns.fetch(other_only).historical_price_count(presenter.price_benchmarks)
  end

  test "single supplier history qualifies and latest exact eligible purchase wins" do
    supplier = comparison_supplier("Only historical supplier", "ERP-ONLY")
    old = purchase_for(supplier, "OLD", "MAT-CABLE", "M", :delivered, 4_800, "JPY", 2.months.ago.to_date)
    latest_date = 1.month.ago.to_date
    purchase_for(supplier, "LATEST-FIRST", "MAT-CABLE", "M", :purchased, 5_000, "JPY", latest_date)
    latest = purchase_for(supplier, "LATEST-TIE", "MAT-CABLE", "M", :delivered, 5_100, "JPY", latest_date)
    purchase_for(supplier, "DRAFT", "MAT-CABLE", "M", :draft, 9_999, "JPY", Date.current)
    purchase_for(supplier, "WRONG-UOM", "MAT-CABLE", "EA", :delivered, 1, "JPY", Date.current)
    purchase_for(supplier, "WRONG-MATERIAL", "MAT-OTHER", "M", :delivered, 1, "JPY", Date.current)
    PurchaseHistory.create!(po_order: "NO-CURRENCY", po_position: "10",
                            supplier_erp_vendor_id: supplier.erp_vendor_id, purchase_date: Date.current,
                            erp_material: "MAT-CABLE", description: "Cable", quantity: 1,
                            unit_price: 1, price_unit: 1, currency: nil, unit_of_measure: "M",
                            status: :delivered, source_system: "SAP")
    PurchaseHistory.create!(po_order: "NO-PRICE", po_position: "10",
                            supplier_erp_vendor_id: supplier.erp_vendor_id, purchase_date: Date.current,
                            erp_material: "MAT-CABLE", description: "Cable", quantity: 1,
                            unit_price: nil, price_unit: 1, currency: "JPY", unit_of_measure: "M",
                            status: :delivered, source_system: "SAP")

    presenter = SupplierComparisonPresenter.new(@group, user: @buyer)
    benchmark = presenter.price_benchmarks.sole
    price = presenter.columns.sole.historical_price_for(benchmark)

    assert_equal 1, benchmark.supplier_count
    assert_equal latest, price.record
    assert_not_equal old, price.record
    assert_equal BigDecimal("5100"), price.amount
    assert_equal "JPY", price.currency
  end

  test "deduplicates repeated material identities while preserving distinct units and non-catalog materials" do
    @project.items.create!(item_group: @group, description: "Repeated cable", erp_material: "MAT-CABLE",
                           quantity: 2, unit_of_measure: "M")
    @project.items.create!(item_group: @group, description: "Cable kit", erp_material: "MAT-CABLE",
                           quantity: 1, unit_of_measure: "EA")
    @project.items.create!(item_group: @group, description: "Custom assembly", erp_material: nil,
                           quantity: 1, unit_of_measure: "EA")
    supplier = comparison_supplier("Multi-unit supplier", "ERP-MULTI-UNIT")
    purchase_for(supplier, "METER", "MAT-CABLE", "M", :delivered, 10, "USD", Date.current)
    purchase_for(supplier, "EACH", "MAT-CABLE", "EA", :delivered, 30, "USD", Date.current)

    presenter = SupplierComparisonPresenter.new(@group, user: @buyer)

    benchmark_identities = presenter.price_benchmarks.map do |benchmark|
      [benchmark.erp_material, benchmark.unit_of_measure]
    end
    assert_equal [%w[MAT-CABLE M], %w[MAT-CABLE EA]], benchmark_identities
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
