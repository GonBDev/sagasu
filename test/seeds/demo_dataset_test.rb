require "test_helper"

class DemoDatasetTest < ActiveSupport::TestCase # rubocop:disable Metrics/ClassLength
  ROOT_FILES = {
    suppliers: ["seed-supplier.yml", "suppliers"],
    projects: ["seed-projects.yml", "projects"],
    alternative_projects: ["seed-projects_aternative.yml", "projects"],
    items: ["seed-items.yml", "items"],
    reviews: ["seed-reviews.yml", "reviews"],
    purchases: ["db/seed-purchase-histories.yml", "purchase_histories"],
    homologations: ["db/seed-homologations.yml", "homologations"],
    enablement: ["db/seed-enablement.yml", "reference_lists"]
  }.freeze

  test "coordinated fictional datasets have the expected volume and unique external identities" do
    expected_counts = { suppliers: 157, purchases: 872, homologations: 152, reviews: 320,
                        projects: 21, items: 340, alternative_projects: 20, enablement: 2 }
    actual_counts = expected_counts.keys.index_with { |name| rows(name).size }
    assert_equal expected_counts, actual_counts

    assert_unique(rows(:suppliers).map { |row| row.fetch("erp_vendor_id") })
    assert_unique(rows(:projects).map { |row| row.fetch("slug") })
    assert_unique(rows(:purchases).map { |row| row.values_at("source_system", "po_order", "po_position") })
    assert_unique(rows(:homologations).map do |row|
      row.values_at("source_system", "supplier_erp_vendor_id", "certification_office", "certificate_number")
    end)
    assert_unique(rows(:reviews).map do |row|
      row.values_at("supplier_erp_vendor_id", "user_email", "comment")
    end)
  end

  test "references classifications and configured project values are consistent" do
    supplier_ids = rows(:suppliers).pluck("erp_vendor_id").to_set
    project_slugs = rows(:projects).pluck("slug").to_set
    demo_users = %w[base buyer01 buyer02 boss manager keyuser auditor admin]
                 .to_set { |name| "#{name}@sagasu.ai" }
    enablement = rows(:enablement).to_h do |list|
      [list.fetch("code"), list.fetch("values").select { |value| value.fetch("active", true) }.pluck("code").to_set]
    end

    assert_empty(rows(:reviews).reject { |row| supplier_ids.include?(row.fetch("supplier_erp_vendor_id")) })
    assert_empty(rows(:reviews).reject { |row| demo_users.include?(row.fetch("user_email")) })
    assert_empty(rows(:items).reject { |row| project_slugs.include?(row.fetch("project_slug")) })
    assert_empty(rows(:projects).reject { |row| enablement.fetch("CURRENCIES").include?(row.fetch("budget_currency")) })
    unsupported_items = rows(:items).reject do |row|
      enablement.fetch("UNITS_OF_MEASURE").include?(row.fetch("unit_of_measure"))
    end
    assert_empty unsupported_items
    assert_equal Homologation::HOMOLOGATION_LABELS.keys.sort,
                 rows(:homologations).pluck("homologation_type").uniq.sort
    assert_equal PurchaseHistory.statuses.keys.sort, rows(:purchases).pluck("status").uniq.sort

    scopes = rows(:homologations).map { |row| row.values_at("supplier_erp_vendor_id", "homologation_type") }
    assert_unique(scopes)
    assert(rows(:purchases).any? { |row| !supplier_ids.include?(row.fetch("supplier_erp_vendor_id")) })
    assert(rows(:homologations).any? { |row| !supplier_ids.include?(row.fetch("supplier_erp_vendor_id")) })
  end

  test "Kagoshima requisition and cable supplier scenario remain coordinated" do
    project = rows(:projects).find { |row| row.fetch("erp_rfq") == "P201-E001" }
    assert_equal "buyer01@sagasu.ai", project.fetch("buyer_email")
    assert_equal 2_000_000, project.fetch("budget_amount")
    assert_equal "USD", project.fetch("budget_currency")

    project_items = rows(:items).select { |row| row.fetch("project_slug") == project.fetch("slug") }
    assert_equal 8, project_items.size
    assert_equal(3, project_items.count { |row| row.fetch("erp_material").nil? })
    assert_equal %w[10002001 10002002 10002003 10003001 10003002],
                 project_items.pluck("erp_material").compact.sort

    scenario_ids = %w[ERP-0151 ERP-0152 ERP-0153 ERP-0154 ERP-0155 ERP-0156 ERP-0157]
    assert_equal scenario_ids, rows(:suppliers).pluck("erp_vendor_id") & scenario_ids
    assert_empty supplier_records(:purchases, "ERP-0153")
    assert_empty supplier_records(:reviews, "ERP-0153")
    assert_empty supplier_records(:homologations, "ERP-0155")
    assert_benchmark("ERP-0151", "JPY", BigDecimal("4800"))
    assert_benchmark("ERP-0152", "JPY", BigDecimal("4250"))
    assert_benchmark("ERP-0154", "JPY", BigDecimal("4450"))
    assert_benchmark("ERP-0155", "USD", BigDecimal("28"))
  end

  test "external dates quantities and authoritative subtotals are internally consistent" do
    assert(rows(:purchases).all? { |row| row.fetch("po_position").match?(/\A\d{5}\z/) })
    assert(rows(:purchases).all? { |row| BigDecimal(row.fetch("price_unit")).positive? })
    assert rows(:purchases).all? do |row|
      expected = BigDecimal(row.fetch("quantity")) * BigDecimal(row.fetch("unit_price")) /
                 BigDecimal(row.fetch("price_unit"))
      (expected - BigDecimal(row.fetch("subtotal"))).abs <= BigDecimal("0.01")
    end
    assert rows(:homologations).all? do |row|
      Date.iso8601(row.fetch("expiration_date")) >= Date.iso8601(row.fetch("certificate_date"))
    end

    material_units = (rows(:items) + rows(:purchases))
                     .reject { |row| row["erp_material"].blank? }
                     .group_by { |row| row.fetch("erp_material") }
                     .transform_values { |records| records.pluck("unit_of_measure").compact.uniq }
    assert_empty(material_units.select { |_material, units| units.many? })
  end

  private

  def rows(name)
    @rows ||= {}
    @rows[name] ||= begin
      file, root_key = ROOT_FILES.fetch(name)
      YAML.safe_load_file(Rails.root.join(file)).fetch(root_key)
    end
  end

  def assert_unique(values)
    assert_equal values.size, values.uniq.size
  end

  def supplier_records(dataset, supplier_id)
    rows(dataset).select { |row| row.fetch("supplier_erp_vendor_id") == supplier_id }
  end

  def assert_benchmark(supplier_id, currency, amount)
    records = supplier_records(:purchases, supplier_id).select do |row|
      row.fetch("erp_material") == "10002001" && row.fetch("status").in?(%w[purchased delivered])
    end
    assert records.any?
    assert(records.all? { |row| row.fetch("currency") == currency })
    assert records.all? do |row|
      BigDecimal(row.fetch("unit_price")) / BigDecimal(row.fetch("price_unit")) == amount
    end
  end
end
