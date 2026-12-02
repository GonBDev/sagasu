require "test_helper"
require "tempfile"
require Rails.root.join("db/seeds/supplier_history_loader")

class SupplierHistorySeedTest < ActiveSupport::TestCase
  test "fictional datasets have requested volume and matched and unmatched ERP IDs" do
    purchase_rows = YAML.safe_load_file(Rails.root.join("db/seed-purchase-histories.yml")).fetch("purchase_histories")
    homologation_rows = YAML.safe_load_file(Rails.root.join("db/seed-homologations.yml")).fetch("homologations")
    supplier_ids = YAML.safe_load_file(Rails.root.join("seed-supplier.yml")).fetch("suppliers")
                       .pluck("erp_vendor_id").to_set

    assert_equal 872, purchase_rows.size
    assert_equal 326, purchase_rows.pluck("po_order").uniq.size
    assert_equal 152, homologation_rows.size
    assert(purchase_rows.any? { |row| supplier_ids.include?(row.fetch("supplier_erp_vendor_id")) })
    assert(purchase_rows.any? { |row| !supplier_ids.include?(row.fetch("supplier_erp_vendor_id")) })
    assert(homologation_rows.any? { |row| supplier_ids.include?(row.fetch("supplier_erp_vendor_id")) })
    assert(homologation_rows.any? { |row| !supplier_ids.include?(row.fetch("supplier_erp_vendor_id")) })
    assert(purchase_rows.all? { |row| row.fetch("po_position").match?(/\A\d{5}\z/) })
  end

  test "loader is idempotent and preserves identical external records" do
    with_seed_files do |purchase_path, homologation_path|
      first = SupplierHistoryLoader.load!(purchase_path:, homologation_path:)
      second = SupplierHistoryLoader.load!(purchase_path:, homologation_path:)

      assert_equal({ rows: 1, created: 1, unchanged: 0 }, first.fetch(:purchase_histories))
      assert_equal({ rows: 1, created: 1, unchanged: 0 }, first.fetch(:homologations))
      assert_equal({ rows: 1, created: 0, unchanged: 1 }, second.fetch(:purchase_histories))
      assert_equal({ rows: 1, created: 0, unchanged: 1 }, second.fetch(:homologations))
    end
  end

  test "loader refuses to overwrite a changed external record" do
    with_seed_files do |purchase_path, homologation_path|
      SupplierHistoryLoader.load!(purchase_path:, homologation_path:)
      purchase_data = YAML.safe_load_file(purchase_path)
      purchase_data.fetch("purchase_histories").first["description"] = "Changed outside Sagasu"
      File.write(purchase_path, purchase_data.to_yaml)

      error = assert_raises(ArgumentError) do
        SupplierHistoryLoader.load!(purchase_path:, homologation_path:)
      end
      assert_match(/was not overwritten/, error.message)
      assert_equal "Historical structural steel", PurchaseHistory.find_by!(po_order: "4500000001").description
    end
  end

  test "loader rolls back both datasets when either dataset is invalid" do
    with_seed_files(expiration_date: "2025-12-31") do |purchase_path, homologation_path|
      assert_no_difference ["PurchaseHistory.count", "Homologation.count"] do
        assert_raises(ArgumentError) do
          SupplierHistoryLoader.load!(purchase_path:, homologation_path:)
        end
      end
    end
  end

  private

  def with_seed_files(expiration_date: "2027-12-31")
    Tempfile.create(["purchase-history", ".yml"]) do |purchase_file|
      Tempfile.create(["homologations", ".yml"]) do |homologation_file|
        purchase_file.write({ "purchase_histories" => [purchase_row] }.to_yaml)
        purchase_file.flush
        homologation_file.write(
          { "homologations" => [homologation_row(expiration_date:)] }.to_yaml
        )
        homologation_file.flush
        yield Pathname(purchase_file.path), Pathname(homologation_file.path)
      end
    end
  end

  def purchase_row
    {
      "po_order" => "4500000001", "po_position" => "00010",
      "supplier_erp_vendor_id" => "000099001", "buyer" => "JP-BUYER-01",
      "purchase_date" => "2026-01-01", "erp_material" => "MAT-001",
      "description" => "Historical structural steel", "unit_of_measure" => "KG",
      "quantity" => "10.000000", "currency" => "JPY", "unit_price" => "250.000000",
      "price_unit" => "1.000000", "subtotal" => "2500.0000", "status" => "delivered",
      "source_system" => "SAP", "last_synced_at" => "2026-12-01T06:00:00Z"
    }
  end

  def homologation_row(expiration_date:)
    {
      "supplier_erp_vendor_id" => "000099001", "certificate_number" => "BV-JP-TEST-001",
      "certificate_date" => "2026-01-01", "expiration_date" => expiration_date,
      "certification_office" => "BV", "homologation_type" => "full_goods",
      "notes" => "Fictional test certificate.", "source_system" => "BUREAU_VERITAS",
      "last_synced_at" => "2026-12-01T06:30:00Z"
    }
  end
end
