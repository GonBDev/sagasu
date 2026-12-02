require "test_helper"

class SuppliersControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test "directory links to supplier details and shows saved fields" do
    user = User.create!(email: "supplier-reader@example.test", password: "test-password")
    supplier = Supplier.create!(name: "Demo supplier", erp_vendor_id: "DEMO-SHOW", active: false, tags: ["rebar"])
    sign_in user

    get suppliers_path
    assert_select "a[href=?]", supplier_path(supplier), text: supplier.name

    get supplier_path(supplier)
    assert_response :success
    assert_select "h1", supplier.name
    assert_select "dd", "DEMO-SHOW"
    assert_select ".supplier-status", "Inactive"
    assert_select ".supplier-detail__tags span", "rebar"
    assert_select "dd", "—"
  end

  test "supplier details require sign in" do
    supplier = Supplier.create!(name: "Demo supplier")

    get supplier_path(supplier)
    assert_redirected_to new_user_session_path
  end

  test "supplier profile links only safe website values" do
    user = User.create!(email: "supplier-links@example.test", password: "test-password")
    safe_supplier = Supplier.create!(name: "Safe website", website: "supplier.example.test")
    unsafe_supplier = Supplier.create!(name: "Unsafe website", website: "javascript:alert(1)")
    sign_in user

    get supplier_path(safe_supplier)
    assert_select "a[href='https://supplier.example.test'][target='_blank'][rel='noopener noreferrer']"

    get supplier_path(unsafe_supplier)
    assert_select "a[href^='javascript:']", count: 0
    assert_select ".supplier-detail__info-grid dd", text: "javascript:alert(1)"
  end

  test "directory search includes ERP references and all statuses" do
    user = User.create!(email: "supplier-searcher@example.test", password: "test-password")
    active_supplier = Supplier.create!(name: "Steel supplier", erp_vendor_id: "ERP-STEEL", active: true, tags: ["rebar"])
    inactive_supplier = Supplier.create!(name: "Former supplier", active: false, tags: ["rebar"])
    sign_in user

    headers = { "Turbo-Frame" => "supplier-directory-results" }
    get suppliers_path, params: { q: "rebar" }, headers: headers
    assert_response :success
    assert_select "turbo-frame#supplier-directory-results[data-turbo-action='replace']" do
      assert_select "a[href=?][data-turbo-frame='_top']", supplier_path(active_supplier), text: active_supplier.name
      assert_select "a[href=?][data-turbo-frame='_top']", supplier_path(inactive_supplier), text: inactive_supplier.name
      assert_select "a", text: "Clear filters"
    end

    get suppliers_path, params: { q: "ERP-STEEL" }, headers: headers
    assert_select "a[href=?]", supplier_path(active_supplier), minimum: 1

    get suppliers_path, headers: headers
    assert_response :success
    assert_select "turbo-frame#supplier-directory-results a[href=?]", supplier_path(inactive_supplier)
  end


  test "combined filters and table mode use the same result set" do
    user = User.create!(email: "supplier-filterer@example.test", password: "test-password")
    matching = Supplier.create!(name: "Matching supplier", category: "Steel", country_code: "PE", city: "Lima", size: :mid, active: false)
    Supplier.create!(name: "Other supplier", category: "Concrete", country_code: "CL", city: "Santiago", size: :big, active: true)
    sign_in user

    get suppliers_path, params: { category: "Steel", country: "PE", location: "Lima", size: "mid", status: "inactive", display: "table" }

    assert_response :success
    assert_select ".supplier-table"
    assert_select "a[href=?]", supplier_path(matching), minimum: 1
    assert_select ".supplier-card", count: 0
    assert_select "input[name='display'][value='table']"
    assert_select ".supplier-filters__active span", text: /Status: Inactive/
  end

  test "directory paginates without losing display and filter parameters" do
    user = User.create!(email: "supplier-pagination@example.test", password: "test-password")
    25.times { |index| Supplier.create!(name: format("Paged supplier %02d", index), active: true) }
    sign_in user

    get suppliers_path, params: { status: "active", display: "table" }

    assert_select ".supplier-table tbody tr", count: SuppliersController::PER_PAGE
    assert_select "a[href*='page=2'][href*='display=table'][href*='status=active']", text: "Next"

    get suppliers_path, params: { status: "active", display: "table", page: 2 }
    assert_select ".supplier-table tbody tr", count: 1
  end
end
