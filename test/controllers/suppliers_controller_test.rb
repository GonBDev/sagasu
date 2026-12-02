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

  test "base-only user cannot see or directly request historical sections" do
    user = account("base-history", :base)
    supplier = Supplier.create!(name: "Protected supplier", erp_vendor_id: "PROTECTED")
    sign_in user
    get supplier_path(supplier)
    assert_response :success
    assert_select "a", text: "Purchase History", count: 0
    assert_select "a", text: "Homologation", count: 0
    get supplier_path(supplier, section: "purchase_history")
    assert_response :forbidden
    get supplier_path(supplier, section: "homologation")
    assert_response :forbidden
  end

  test "approved roles can access supplier-scoped purchases and prices" do
    SupplierPolicy::HISTORICAL_DATA_ROLES.each do |role|
      user = account("history-#{role}", role)
      supplier = Supplier.create!(name: "#{role} supplier", erp_vendor_id: "ERP-#{role.to_s.upcase}")
      purchase = purchase_for(supplier, po_order: "PO-#{role}")
      sign_in user
      get supplier_path(supplier, section: "purchase_history")
      assert_response :success
      assert_select "td", text: /#{Regexp.escape(purchase.po_order)}/
      assert_select "th", text: "Unit price"
      sign_out user
    end
  end

  test "purchase history filters, paginates, and never crosses ERP vendors" do
    user = account("purchase-filter", :buyer)
    supplier = Supplier.create!(name: "Target supplier", erp_vendor_id: "ERP-TARGET")
    other = Supplier.create!(name: "Other supplier", erp_vendor_id: "ERP-OTHER")
    26.times do |index|
      purchase_for(supplier, po_order: format("TARGET-%02d", index), po_position: index.to_s,
                             description: index.zero? ? "Stainless fastener" : "Concrete",
                             currency: index.zero? ? "EUR" : "USD")
    end
    purchase_for(other, po_order: "SECRET-PO", description: "Stainless fastener", currency: "EUR")
    sign_in user
    get supplier_path(supplier, section: "purchase_history")
    assert_select ".supplier-history__table tbody tr", count: SuppliersController::PURCHASE_HISTORY_PER_PAGE
    assert_select "a", text: "Next"
    assert_select "td", text: "SECRET-PO", count: 0
    get supplier_path(supplier, section: "purchase_history", description: "stainless", currency: "EUR")
    assert_select ".supplier-history__table tbody tr", count: 1
    assert_select "td", text: /TARGET-00/
  end

  test "homologations are grouped by model-calculated validity" do
    user = account("certificate-reader", :viewer)
    supplier = Supplier.create!(name: "Certified supplier", erp_vendor_id: "ERP-CERT")
    create_certificate(supplier, "CURRENT", Date.current - 10.days, Date.current + 90.days)
    create_certificate(supplier, "FUTURE", Date.current + 10.days, Date.current + 100.days)
    create_certificate(supplier, "EXPIRED", Date.current - 100.days, Date.current - 10.days)
    sign_in user
    get supplier_path(supplier, section: "homologation")
    assert_response :success
    assert_select "h3", text: /Current certificates/
    assert_select "h3", text: /Future certificates/
    assert_select "h3", text: /Historical expired certificates/
    assert_select ".certificate-status--valid", text: /Valid/
    assert_select ".certificate-status--not_yet_valid", text: /Not yet valid/
    assert_select ".certificate-status--expired", text: /Expired/
  end

  test "suppliers without ERP history show neutral empty states" do
    user = account("empty-history", :auditor)
    supplier = Supplier.create!(name: "No ERP supplier")
    sign_in user
    get supplier_path(supplier, section: "purchase_history")
    assert_select "h3", "No purchase history records found."
    get supplier_path(supplier, section: "homologation")
    assert_select "h3", "No homologation records available."
  end

  private

  def account(name, *roles)
    user = User.create!(email: "#{name}@example.test", password: "test-password")
    roles.each { |role| user.user_roles.create!(role: role) }
    user
  end

  def purchase_for(supplier, po_order:, po_position: "10", description: "Steel", currency: "USD")
    PurchaseHistory.create!(po_order: po_order, po_position: po_position,
                            supplier_erp_vendor_id: supplier.erp_vendor_id, buyer: "A. Buyer",
                            purchase_date: Date.current, erp_material: "MAT-1", description: description,
                            unit_of_measure: "EA", quantity: 2, currency: currency, unit_price: 5,
                            price_unit: 1, subtotal: 10, status: :purchased, source_system: "SAP")
  end

  def create_certificate(supplier, number, starts_on, expires_on)
    Homologation.create!(supplier_erp_vendor_id: supplier.erp_vendor_id, certificate_number: number,
                         certificate_date: starts_on, expiration_date: expires_on,
                         certification_office: "BV", homologation_type: :full_goods, source_system: "SAP")
  end
end
