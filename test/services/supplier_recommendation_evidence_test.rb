require "test_helper"

class SupplierRecommendationEvidenceTest < ActiveSupport::TestCase
  setup do
    @buyer = User.create!(email: "evidence-buyer@example.test", password: "test-password")
    @buyer.user_roles.create!(role: :buyer)
    @project = @buyer.projects.create!(title: "Electrical upgrade")
    @group = @project.item_groups.create!(title: "Cable trays")
    @group.items.create!(project: @project, description: "Galvanized electrical cable trays",
                         erp_material: "MAT-CABLE-01", quantity: 100, unit_of_measure: "EA")
  end

  test "combines catalog and exact ERP history candidates without prices" do
    catalog = Supplier.create!(name: "Cable Tray Catalog", active: true, category: "Electrical", tags: ["cable trays"])
    historical = Supplier.create!(name: "Sparse Master Record", active: true, erp_vendor_id: "ERP-HISTORY")
    purchase = purchase_for(historical, erp_material: "MAT-CABLE-01", description: "Unhelpful imported description")
    copied_attributes = purchase.attributes.except(
      "id", "created_at", "updated_at", "supplier_erp_vendor_id", "po_order"
    )
    PurchaseHistory.create!(copied_attributes.merge(supplier_erp_vendor_id: "UNKNOWN-VENDOR", po_order: "UNKNOWN-PO"))

    result = service.call
    ids = result.fetch(:candidates).map { |candidate| candidate.fetch(:supplier_id) }
    assert_includes ids, catalog.id
    assert_includes ids, historical.id
    assert_equal ids.uniq, ids

    evidence = result.fetch(:candidates).find { |candidate| candidate.fetch(:supplier_id) == historical.id }
    assert_equal [purchase.id], evidence.fetch(:purchase_evidence).pluck(:purchase_history_id)
    refute_includes JSON.generate(result), "unit_price"
    refute_includes JSON.generate(result), "subtotal"
    refute_includes ids, Supplier.find_by(erp_vendor_id: "UNKNOWN-VENDOR")&.id
  end

  test "ranks relevant evidence ahead of unrelated recency and bounds positions" do
    supplier = Supplier.create!(name: "Electrical supplier", active: true, erp_vendor_id: "ERP-BOUND")
    relevant = purchase_for(supplier, erp_material: "MAT-CABLE-01", description: "Cable tray exact match",
                                      purchase_date: 2.years.ago.to_date, po_order: "EXACT")
    7.times do |index|
      purchase_for(supplier, erp_material: "OTHER-#{index}", description: "Cable tray accessory #{index}",
                             purchase_date: index.days.ago.to_date, po_order: "PO-#{index}", po_position: index.to_s)
    end

    evidence = service.call.fetch(:candidates).find { |candidate| candidate.fetch(:supplier_id) == supplier.id }
    purchases = evidence.fetch(:purchase_evidence)
    assert_equal SupplierRecommendationEvidence::MAX_PURCHASES_PER_CANDIDATE, purchases.size
    assert_equal relevant.id, purchases.first.fetch(:purchase_history_id)
    assert_equal 8, evidence.dig(:purchase_summary, :relevant_positions)
  end

  test "provides calculated certificate states and scope without interpreting preliminary as full coverage" do
    supplier = Supplier.create!(name: "Cable certificate supplier", active: true, erp_vendor_id: "ERP-CERT-EVIDENCE")
    current = certificate_for(supplier, :full_goods, Date.current - 1.month, Date.current + 1.year)
    future = certificate_for(supplier, :full_services_onsite, Date.current + 1.month, Date.current + 1.year,
                             number: "FUTURE")
    preliminary = certificate_for(supplier, :preliminary, Date.current - 1.month, Date.current + 10.days,
                                  number: "PRELIMINARY")
    general = certificate_for(supplier, :full_services_general, Date.current - 1.month, Date.current + 1.year,
                              number: "GENERAL")

    records = service.call.fetch(:candidates).find { |candidate| candidate.fetch(:supplier_id) == supplier.id }
                     .fetch(:homologation_evidence).index_by { |record| record.fetch(:homologation_id) }
    assert_equal "valid", records.fetch(current.id).fetch(:validity)
    assert_equal "Full-Goods", records.fetch(current.id).fetch(:homologation_label)
    assert records.fetch(current.id).fetch(:covers_goods)
    assert_equal "not_yet_valid", records.fetch(future.id).fetch(:validity)
    assert records.fetch(future.id).fetch(:covers_services)
    assert records.fetch(future.id).fetch(:covers_onsite_services)
    assert_not records.fetch(future.id).fetch(:covers_general_services)
    assert records.fetch(general.id).fetch(:covers_general_services)
    assert_not records.fetch(general.id).fetch(:covers_onsite_services)
    assert_not records.fetch(preliminary.id).fetch(:covers_goods)
    assert_not records.fetch(preliminary.id).fetch(:covers_services)
    assert_equal 4, records.size
  end

  test "includes only policy-visible AI-usable observations" do
    supplier = Supplier.create!(name: "Cable review supplier", active: true, category: "Cable trays")
    rated = supplier.reviews.create!(user: @buyer, comment: "Eligible rated note", rating: 5, ai_usable: true,
                                     status: :verified)
    unrated = supplier.reviews.create!(user: @buyer, comment: "Eligible unrated note", ai_usable: true)
    supplier.reviews.create!(user: @buyer, comment: "Opted out", rating: 1, ai_usable: false)
    other = User.create!(email: "other-reviewer@example.test", password: "test-password")
    restricted_project = other.projects.create!(title: "Restricted")
    supplier.reviews.create!(user: other, project: restricted_project, visibility: :project,
                             comment: "Restricted note", rating: 2, ai_usable: true)

    observations = service.call.fetch(:candidates).find { |candidate| candidate.fetch(:supplier_id) == supplier.id }
                          .fetch(:observations)
    assert_equal [unrated.id, rated.id], observations.pluck(:review_id)
    assert_nil observations.first.fetch(:rating)
    assert_equal 5, observations.second.fetch(:rating)
    assert_equal "verified", observations.second.fetch(:status)
  end

  test "base-only requester receives catalog candidates without protected evidence" do
    base = User.create!(email: "base-evidence@example.test", password: "test-password")
    base.user_roles.create!(role: :base)
    supplier = Supplier.create!(name: "Cable catalog only", active: true, erp_vendor_id: "ERP-BASE-EVIDENCE",
                                category: "Cable trays")
    purchase_for(supplier, erp_material: "MAT-CABLE-01", description: "Cable trays")
    certificate_for(supplier, :full_goods, Date.current - 1.month, Date.current + 1.year)

    candidate = SupplierRecommendationEvidence.new(@group, user: base).call.fetch(:candidates)
                                              .find { |record| record.fetch(:supplier_id) == supplier.id }
    assert_empty candidate.fetch(:purchase_evidence)
    assert_empty candidate.fetch(:homologation_evidence)
    assert_empty candidate.fetch(:observations)
  end

  private

  def service
    SupplierRecommendationEvidence.new(@group, user: @buyer)
  end

  def purchase_for(supplier, erp_material:, description:, purchase_date: Date.current, po_order: "PO-1",
                   po_position: "10")
    PurchaseHistory.create!(po_order: po_order, po_position: po_position,
                            supplier_erp_vendor_id: supplier.erp_vendor_id,
                            purchase_date: purchase_date, erp_material: erp_material, description: description,
                            unit_of_measure: "EA", quantity: 1, currency: "USD", unit_price: 99,
                            price_unit: 1, subtotal: 99, status: :delivered, source_system: "SAP")
  end

  def certificate_for(supplier, type, starts_on, expires_on, number: SecureRandom.hex(4))
    Homologation.create!(supplier_erp_vendor_id: supplier.erp_vendor_id, certificate_number: number,
                         certificate_date: starts_on, expiration_date: expires_on, certification_office: "BV",
                         homologation_type: type, source_system: "PORTAL")
  end
end
