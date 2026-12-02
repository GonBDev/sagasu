require "test_helper"

class SupplierComparisonsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @buyer = account("comparison-owner", :buyer)
    @project = @buyer.projects.create!(title: "Office restoration")
    @group = @project.item_groups.create!(title: "Masonry")
    @project.items.create!(item_group: @group, description: "Brick", erp_material: "MAT-BRICK",
                           quantity: 1, unit_of_measure: "EA")
    @listed_supplier = Supplier.create!(name: "Listed Masonry", active: true, category: "Masonry")
    @listed = @group.group_suppliers.create!(supplier: @listed_supplier, source: :search, selected: true)
    @ai_supplier = Supplier.create!(name: "AI Masonry", active: true)
    @ai_candidate = @group.group_suppliers.create!(supplier: @ai_supplier, source: :ai, ai_suggested: true,
                                                   ai_reason: "Relevant masonry category.")
    sign_in @buyer
  end

  test "editable owner sees comparison controls and supported table rows" do
    get comparison_project_item_group_path(@project, @group)

    assert_response :success
    assert_select ".supplier-comparison__topbar" do
      assert_select ".supplier-comparison__header", text: /Supplier comparison for/
      assert_select "h1", text: /“Masonry”/
      assert_select ".supplier-comparison__search-card #comparison-search-title"
    end
    assert_select ".supplier-comparison__back[data-turbo-frame='_top'][href=?]",
                  bidder_list_suppliers_project_path(@project, anchor: dom_id(@group, :supplier_search))
    assert_select ".supplier-comparison__table thead th", minimum: 3
    assert_select ".supplier-comparison__table th", text: /Historical unit price/
    assert_select ".supplier-comparison__table thead a[href=?][target='_blank'][rel='noopener noreferrer'][data-turbo='false']",
                  supplier_path(@listed_supplier), text: /opens in a new tab/
    assert_select ".comparison-homologation--missing", text: /No homologation record/
    assert_select "a[data-action='click->comparison-dialog#open']", count: 0
    assert_select "dialog.comparison-dialog[aria-labelledby='comparison-dialog-title']" \
                  "[data-action*='click->comparison-dialog#backdrop']" \
                  "[data-action*='cancel->comparison-dialog#cancel']" do
      assert_select "button[data-comparison-dialog-target='close']", text: /Close/
      assert_select "button[data-comparison-dialog-target='back'][hidden][disabled]", text: /Back/
      assert_select "turbo-frame#comparison-details-frame[data-comparison-dialog-target='frame']"
    end
    assert_select "form[action=?]", promote_path(@ai_candidate)
    assert_select "form[action=?][data-turbo-confirm*=?]", remove_path(@listed), "draft bidder list"
  end

  test "available evidence opens authorized frame sections and keeps full-page fallbacks" do
    review, certificate, relevant_purchase = create_comparison_evidence
    irrelevant_purchase = purchase_for("PO-OTHER", "OTHER-MATERIAL")

    get comparison_project_item_group_path(@project, @group)
    assert_response :success
    assert_select "a[href*='comparison_section=reviews'][data-action='click->comparison-dialog#open']"
    assert_select "a[href*='comparison_section=homologations'][data-action='click->comparison-dialog#open']"
    assert_select "a[href*='comparison_section=purchase_history']" \
                  "[data-action='click->comparison-dialog#open']", minimum: 1
    assert_select "a[href$='#supplier-reviews']"
    assert_select "a[href$='#homologations-heading']"
    assert_select "a[href$='#purchase-history-heading']", minimum: 1

    get comparison_details_path("reviews", section: "observations"), headers: frame_headers
    assert_response :success
    assert_select "turbo-frame#comparison-details-frame"
    assert_select "##{ActionView::RecordIdentifier.dom_id(review)}.supplier-observation"
    assert_select ".supplier-observation__status--verified", text: /Verified/
    assert_select ".supplier-observation .review-rating", text: /5\/5/
    assert_select "a[data-action='click->comparison-dialog#navigate'][href*='comparison_record_id=#{review.id}']"

    get comparison_details_path("homologations", section: "homologation"), headers: frame_headers
    assert_response :success
    assert_select "##{ActionView::RecordIdentifier.dom_id(certificate)}.supplier-certificate"
    assert_select "a[data-action='click->comparison-dialog#navigate'][href*='comparison_record_id=#{certificate.id}']"

    purchase_path = comparison_details_path("purchase_history", section: "purchase_history")
    get purchase_path, headers: frame_headers
    assert_response :success
    assert_select "##{ActionView::RecordIdentifier.dom_id(relevant_purchase)}", text: /PO-RELEVANT/
    assert_select "##{ActionView::RecordIdentifier.dom_id(irrelevant_purchase)}", count: 0
    assert_select "th", text: "Unit price"
    assert_select ".comparison-details__header", text: /match ERP materials in “Masonry”/

    get comparison_details_path("reviews", section: "observations", comparison_record_id: review.id),
        headers: frame_headers
    assert_response :success
    assert_select "##{ActionView::RecordIdentifier.dom_id(review)}.supplier-observation", count: 1
    assert_select "a[data-action='click->comparison-dialog#navigate']", count: 0

    get purchase_path
    assert_response :success
    assert_select "main.supplier-detail #purchase-history-heading"
    assert_select ".supplier-history__filters"
  end

  test "protected comparison frames reject unauthorized direct requests" do
    create_comparison_evidence
    base_user = account("comparison-frame-base", :base)
    sign_in base_user

    {
      "reviews" => "observations",
      "homologations" => "homologation",
      "purchase_history" => "purchase_history"
    }.each do |comparison_section, section|
      get comparison_details_path(comparison_section, section: section), headers: frame_headers
      assert_response :forbidden
    end
  end

  test "AI-cited related purchases appear in comparison and its details frame" do
    @ai_supplier.update!(erp_vendor_id: "ERP-AI-RELATED")
    cited_purchase = PurchaseHistory.create!(
      po_order: "PO-AI-CITED", po_position: "10", supplier_erp_vendor_id: @ai_supplier.erp_vendor_id,
      purchase_date: Date.current, erp_material: "RELATED-MATERIAL", description: "Related masonry finish",
      unit_of_measure: "EA", quantity: 20, currency: "USD", unit_price: 50, price_unit: 10,
      subtotal: 100, status: :delivered, source_system: "SAP"
    )
    ai_run = AiRun.create!(
      project: @project, user: @buyer, kind: :supplier_suggestion, status: "completed",
      output: [{ supplier_id: @ai_supplier.id, reason: @ai_candidate.ai_reason,
                 purchase_history_ids: [cited_purchase.id], homologation_ids: [], review_ids: [],
                 limitations: [] }].to_json
    )
    @ai_candidate.update!(ai_run: ai_run)

    get comparison_project_item_group_path(@project, @group)
    assert_response :success
    assert_select ".supplier-comparison__table", text: /1 relevant PO position/

    path = supplier_path(
      @ai_supplier,
      section: "purchase_history",
      comparison_section: "purchase_history",
      comparison_project_id: @project.id,
      comparison_item_group_id: @group.id
    )
    get path, headers: frame_headers

    assert_response :success
    assert_select "##{ActionView::RecordIdentifier.dom_id(cited_purchase)}", text: /PO-AI-CITED/
    assert_select ".comparison-details__header", text: /explicitly cited by.*saved AI recommendation/m
  end

  test "auditor can read but cannot mutate comparison" do
    auditor = account("comparison-auditor", :auditor)
    sign_in auditor

    get comparison_project_item_group_path(@project, @group)
    assert_response :success
    assert_select ".supplier-comparison__readonly"
    assert_select "#comparison-search-title", count: 0
    assert_select ".supplier-comparison__column-actions", count: 0

    assert_raises(Pundit::NotAuthorizedError) do
      patch promote_path(@ai_candidate)
    end
  end

  test "locked project is readable but owner mutation is denied" do
    @project.update!(status: :pending_approval)

    get comparison_project_item_group_path(@project, @group)
    assert_response :success
    assert_select ".supplier-comparison__readonly"

    assert_raises(Pundit::NotAuthorizedError) do
      delete remove_path(@listed)
    end
  end

  test "search adds a manual candidate without adding it to bidder list and prevents duplicates" do
    newcomer = Supplier.create!(name: "Newcomer Brick", active: true, category: "Masonry")

    get comparison_project_item_group_path(@project, @group, q: "Newcomer")
    assert_response :success
    assert_select "form[action=?]", add_comparison_supplier_project_item_group_path(@project, @group)
    assert_select "[data-controller='comparison-search'] input[data-comparison-search-target='input']"
    assert_select "[data-comparison-search-target='results']" do
      assert_select "header", text: /Search results.*1 supplier/
      assert_select "button[data-action='comparison-search#close']", text: /Close results/
      assert_select "a[href=?][target='_blank'][rel='noopener noreferrer'][data-turbo='false']",
                    supplier_path(newcomer), text: /opens in a new tab/
    end
    assert_equal 2, @group.group_suppliers.count, "searching and closing results must not mutate candidates"

    assert_difference -> { @group.group_suppliers.count }, 1 do
      post add_comparison_supplier_project_item_group_path(@project, @group), params: { supplier_id: newcomer.id }
    end
    candidate = @group.group_suppliers.find_by!(supplier: newcomer)
    assert_not candidate.selected?
    assert candidate.search?
    assert_redirected_to comparison_project_item_group_path(@project, @group)

    assert_no_difference -> { @group.group_suppliers.count } do
      post add_comparison_supplier_project_item_group_path(@project, @group),
           params: { supplier_id: newcomer.id }, as: :turbo_stream
    end
    assert_response :success
    assert_select "turbo-stream[action='replace'][target='supplier-comparison-workspace']", text: /already recorded/i
  end

  test "candidate can be promoted to bidder list with Turbo and HTML fallback" do
    patch promote_path(@ai_candidate), as: :turbo_stream

    assert_response :success
    assert @ai_candidate.reload.selected?
    assert_select "turbo-stream[action='replace'][target='supplier-comparison-workspace']", text: /On bidder list/

    @ai_candidate.update!(selected: false)
    patch promote_path(@ai_candidate)
    assert_redirected_to comparison_project_item_group_path(@project, @group)
    assert @ai_candidate.reload.selected?
  end

  test "removing manual candidate deletes it and selected confirmation names bidder list" do
    delete remove_path(@listed), as: :turbo_stream

    assert_response :success
    assert_not GroupSupplier.exists?(@listed.id)
    assert_select "turbo-stream[action='replace'][target='supplier-comparison-workspace']",
                  text: /removed from the comparison/i
  end

  test "removing AI candidate retains it as declined and preserves existing feedback" do
    @ai_candidate.update!(selected: true, feedback_reason: "Capacity requires confirmation")

    assert_no_difference -> { GroupSupplier.count } do
      delete remove_path(@ai_candidate)
    end

    @ai_candidate.reload
    assert @ai_candidate.declined?
    assert_equal "Capacity requires confirmation", @ai_candidate.feedback_reason
    assert_redirected_to comparison_project_item_group_path(@project, @group)

    get bidder_list_suppliers_project_path(@project)
    assert_select "##{ActionView::RecordIdentifier.dom_id(@ai_candidate, :selection)}", count: 0
  end

  test "fewer than two candidates and missing values are explicit" do
    @ai_candidate.remove_from_comparison!

    get comparison_project_item_group_path(@project, @group)

    assert_response :success
    assert_select ".supplier-comparison__notice", text: /at least two suppliers/i
    assert_select ".supplier-comparison__table", text: /To confirm/
    assert_select "td.comparison-value--missing", text: /To confirm/, minimum: 1
    assert_select ".supplier-comparison__table", text: /0 verified/, count: 0

    row_labels = css_select(".supplier-comparison__table tbody th").map { |heading| heading.text.strip }
    assert_equal ["Candidate origin", "AI rationale"], row_labels.last(2)
  end

  private

  def account(name, *roles)
    user = User.create!(email: "#{name}@example.test", password: "test-password")
    roles.each { |role| user.user_roles.create!(role: role) }
    user
  end

  def promote_path(candidate)
    promote_comparison_supplier_project_item_group_path(
      @project, @group, group_supplier_id: candidate.id
    )
  end

  def remove_path(candidate)
    remove_comparison_supplier_project_item_group_path(
      @project, @group, group_supplier_id: candidate.id
    )
  end

  def comparison_details_path(comparison_section, section:, comparison_record_id: nil)
    supplier_path(
      @listed_supplier,
      section: section,
      comparison_section: comparison_section,
      comparison_project_id: @project.id,
      comparison_item_group_id: @group.id,
      comparison_record_id: comparison_record_id
    )
  end

  def frame_headers
    { "Turbo-Frame" => "comparison-details-frame" }
  end

  def create_comparison_evidence
    @listed_supplier.update!(erp_vendor_id: "ERP-COMPARISON-LISTED")
    review = Review.create!(user: @buyer, supplier: @listed_supplier, project: @project,
                            rating: 5, comment: "Consistent quality", visibility: :project, status: :verified)
    certificate = Homologation.create!(supplier_erp_vendor_id: @listed_supplier.erp_vendor_id,
                                       certificate_number: "CERT-COMPARE", certificate_date: 1.year.ago.to_date,
                                       expiration_date: 1.year.from_now.to_date, certification_office: "BV",
                                       homologation_type: :full_goods, source_system: "PORTAL")
    [review, certificate, purchase_for("PO-RELEVANT", "MAT-BRICK")]
  end

  def purchase_for(order, material)
    PurchaseHistory.create!(po_order: order, po_position: "10", supplier_erp_vendor_id: @listed_supplier.erp_vendor_id,
                            buyer: "A. Buyer", purchase_date: Date.current, erp_material: material,
                            description: "Brick", unit_of_measure: "EA", quantity: 20, currency: "USD",
                            unit_price: 50, price_unit: 10, subtotal: 100, status: :delivered, source_system: "SAP")
  end
end
