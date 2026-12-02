require "test_helper"

class HomologationTest < ActiveSupport::TestCase
  setup { @supplier = Supplier.create!(name: "Certified supplier", erp_vendor_id: "00004321") }

  test "requires external supplier dates office source and a valid type" do
    homologation = Homologation.new
    assert_not homologation.valid?
    %i[supplier_erp_vendor_id certificate_date expiration_date source_system].each do |field|
      assert_includes homologation.errors[field], "can't be blank"
    end
    assert_equal "BV", homologation.certification_office
    assert_includes homologation.errors[:homologation_type], "is not included in the list"
  end

  test "expiration cannot precede certificate date" do
    homologation = Homologation.new(
      valid_attributes(certificate_date: Date.new(2026, 5, 2), expiration_date: Date.new(2026, 5, 1))
    )
    assert_not homologation.valid?
    assert_includes homologation.errors[:expiration_date], "must be on or after the certificate date"
  end

  test "calculates validity states and inclusive boundaries" do
    homologation = Homologation.new(
      valid_attributes(certificate_date: Date.new(2026, 1, 1), expiration_date: Date.new(2026, 12, 31))
    )
    assert_equal :not_yet_valid, homologation.validity_state(on: Date.new(2025, 12, 31))
    assert_equal :valid, homologation.validity_state(on: Date.new(2026, 6, 1))
    assert_equal :expiring_soon, homologation.validity_state(on: Date.new(2026, 12, 1))
    assert_equal :expiring_soon, homologation.validity_state(on: Date.new(2026, 12, 31))
    assert_equal :expired, homologation.validity_state(on: Date.new(2027, 1, 1))
    assert homologation.date_valid?(on: Date.new(2026, 1, 1))
    assert homologation.date_valid?(on: Date.new(2026, 12, 31))
  end

  test "validity scopes retain historical and upcoming certificates" do
    expired = Homologation.create!(valid_attributes(certificate_number: "CERT-OLD",
                                                     certificate_date: Date.new(2024, 1, 1),
                                                     expiration_date: Date.new(2025, 1, 1)))
    current = Homologation.create!(valid_attributes(certificate_number: "CERT-CURRENT",
                                                     certificate_date: Date.new(2026, 1, 1),
                                                     expiration_date: Date.new(2026, 12, 20)))
    future = Homologation.create!(valid_attributes(certificate_number: "CERT-FUTURE",
                                                    certificate_date: Date.new(2027, 1, 1),
                                                    expiration_date: Date.new(2028, 1, 1)))
    date = Date.new(2026, 12, 1)
    assert_equal [current], Homologation.date_valid_on(date).to_a
    assert_equal [expired], Homologation.expired_on(date).to_a
    assert_equal [current], Homologation.expiring_within(30, from: date).to_a
    assert_not_includes Homologation.date_valid_on(date), future
  end

  test "scope helpers distinguish preliminary goods services and both" do
    preliminary = Homologation.new(homologation_type: :preliminary)
    goods = Homologation.new(homologation_type: :goods)
    services = Homologation.new(homologation_type: :services)
    both = Homologation.new(homologation_type: :both)
    assert_not preliminary.covers_goods?
    assert_not preliminary.covers_services?
    assert goods.covers_goods?
    assert_not goods.covers_services?
    assert services.covers_services?
    assert_not services.covers_goods?
    assert both.covers_goods?
    assert both.covers_services?
  end

  test "certificate uniqueness is scoped and missing numbers remain allowed" do
    Homologation.create!(valid_attributes)
    duplicate = Homologation.new(valid_attributes)
    different_supplier = Homologation.new(valid_attributes(supplier_erp_vendor_id: "00009999"))
    assert_not duplicate.valid?
    assert_predicate different_supplier, :valid?
    assert Homologation.create!(valid_attributes(certificate_number: nil, homologation_type: :goods))
    assert Homologation.create!(valid_attributes(certificate_number: nil, homologation_type: :services))
  end

  test "association is optional and certificates survive supplier deletion" do
    matched = Homologation.create!(valid_attributes)
    unknown = Homologation.create!(valid_attributes(certificate_number: "CERT-UNKNOWN",
                                                     supplier_erp_vendor_id: "00009999"))
    assert_equal @supplier, matched.supplier
    assert_nil unknown.supplier
    @supplier.destroy!
    assert Homologation.exists?(matched.id)
    assert_nil matched.reload.supplier
  end

  private

  def valid_attributes(overrides = {})
    {
      supplier_erp_vendor_id: @supplier.erp_vendor_id, certificate_number: "BV-JP-000001",
      certificate_date: Date.new(2026, 1, 1), expiration_date: Date.new(2027, 1, 1),
      certification_office: "BV", homologation_type: "both", source_system: "BUREAU_VERITAS"
    }.merge(overrides)
  end
end
