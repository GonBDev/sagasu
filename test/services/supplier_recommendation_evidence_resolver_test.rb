require "test_helper"

class SupplierRecommendationEvidenceResolverTest < ActiveSupport::TestCase
  test "re-authorizes and re-associates persisted evidence while keeping V1 runs compatible" do
    buyer = User.create!(email: "resolver-buyer@example.test", password: "test-password")
    buyer.user_roles.create!(role: :buyer)
    project = buyer.projects.create!(title: "Resolver project")
    group = project.item_groups.create!(title: "Steel")
    supplier = Supplier.create!(name: "Steel supplier", active: true, erp_vendor_id: "ERP-RESOLVE")
    other = Supplier.create!(name: "Other supplier", active: true, erp_vendor_id: "ERP-OTHER-RESOLVE")
    own_purchase = purchase_for(supplier, "OWN")
    other_purchase = purchase_for(other, "OTHER")
    visible_review = supplier.reviews.create!(user: buyer, comment: "Visible", ai_usable: true)
    opted_out = supplier.reviews.create!(user: buyer, comment: "Opted out", ai_usable: false)
    payload = [{
      supplier_id: supplier.id, reason: "Evidence",
      purchase_history_ids: [own_purchase.id, other_purchase.id], homologation_ids: [],
      review_ids: [visible_review.id, opted_out.id], limitations: ["Confirm capacity."]
    }]
    run = project.ai_runs.create!(user: buyer, kind: :supplier_suggestion, status: "completed",
                                  output: JSON.generate(payload))
    entry = group.group_suppliers.create!(supplier: supplier, source: :ai, ai_suggested: true, ai_run: run)

    resolved = SupplierRecommendationEvidenceResolver.new([entry], user: buyer).call.fetch(entry.id)
    assert_equal [own_purchase.id], resolved.fetch(:purchases).map(&:id)
    assert_equal [visible_review.id], resolved.fetch(:reviews).map(&:id)
    assert_empty resolved.fetch(:limitations)
    assert_not resolved.fetch(:explanation_authorized)

    v1_run = project.ai_runs.create!(user: buyer, kind: :supplier_suggestion, status: "completed",
                                     output: JSON.generate([{ supplier_id: other.id, reason: "Legacy" }]))
    v1_entry = group.group_suppliers.create!(supplier: other, source: :ai, ai_suggested: true,
                                             ai_reason: "Legacy", ai_run: v1_run)
    legacy = SupplierRecommendationEvidenceResolver.new([v1_entry], user: buyer).call.fetch(v1_entry.id)
    assert_empty legacy.fetch(:purchases)
    assert_empty legacy.fetch(:homologations)
    assert_empty legacy.fetch(:reviews)
    assert legacy.fetch(:explanation_authorized)
  end

  private

  def purchase_for(supplier, order)
    PurchaseHistory.create!(po_order: order, po_position: "10", supplier_erp_vendor_id: supplier.erp_vendor_id,
                            description: "Steel", price_unit: 1, status: :delivered, source_system: "SAP")
  end
end
