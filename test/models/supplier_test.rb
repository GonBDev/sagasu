require "test_helper"

class SupplierTest < ActiveSupport::TestCase
  test "directory search matches name ERP category and tags without hiding inactive records" do
    erp = Supplier.create!(name: "Vendor One", erp_vendor_id: "ERP-900", active: false)
    category = Supplier.create!(name: "Vendor Two", category: "Steelwork", active: true)
    tagged = Supplier.create!(name: "Vendor Three", tags: ["facades"], active: true)

    assert_equal [erp], Supplier.directory_search("ERP-900").to_a
    assert_equal [category], Supplier.directory_search("Steelwork").to_a
    assert_equal [tagged], Supplier.directory_search("facades").to_a
  end

  test "directory filters compose across saved supplier attributes" do
    matching = Supplier.create!(name: "Matching", category: "Steel", country_code: "PE", state_name: "Lima", size: :small, active: true)
    Supplier.create!(name: "Other", category: "Steel", country_code: "PE", state_name: "Cusco", size: :small, active: true)

    results = Supplier.filter_directory(category: "Steel", country: "PE", location: "Lima", size: "small", status: "active")

    assert_equal [matching], results.to_a
  end
end
