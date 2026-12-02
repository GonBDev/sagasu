require "test_helper"

class AiSupplierRecommendationsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @buyer = User.create!(email: "bulk-ai-buyer@example.test", password: "test-password")
    @buyer.user_roles.create!(role: :buyer)
    @project = @buyer.projects.create!(title: "Electrical project")
    @cables = group_with_item("Electrical cables", "Power cable")
    @lighting = group_with_item("Electrical lighting", "Power lighting fixture")
    @supplier = Supplier.create!(name: "Electrical Power Supplier", active: true)
    sign_in @buyer
  end

  test "all-groups generation reuses V2 validation and creates one traceable run per group" do
    with_ai_content(valid_content) do
      assert_difference "AiRun.supplier_suggestion.count", 2 do
        post suggest_suppliers_for_all_project_item_groups_path(@project)
      end
    end

    assert_redirected_to bidder_list_suppliers_project_path(@project)
    entries = GroupSupplier.where(item_group: [@cables, @lighting], supplier: @supplier).order(:item_group_id)
    assert_equal 2, entries.size
    assert entries.all?(&:ai_suggested?)
    assert_equal 2, entries.map(&:ai_run_id).uniq.size
    assert(entries.all? { |entry| JSON.parse(entry.ai_run.output).first.key?("limitations") })
  end

  test "provider failures preserve existing suggestions and return the established feedback" do
    existing = @cables.group_suppliers.create!(supplier: @supplier, source: :search, selected: true)
    original = AiClient.method(:chat)
    AiClient.define_singleton_method(:chat) { raise Faraday::ConnectionFailed, "offline" }

    assert_no_difference "AiRun.count" do
      post suggest_suppliers_project_item_group_path(@project, @cables)
    end
    assert_redirected_to bidder_list_suppliers_project_path(@project)
    assert_equal "Could not generate supplier suggestions. Please try again.", flash[:alert]
    assert existing.reload.selected?
    assert existing.search?
  ensure
    AiClient.define_singleton_method(:chat) { original.call } if original
  end

  test "supplier workspace separates selected suppliers from suggestions and moves them through existing actions" do
    manual = Supplier.create!(name: "Manual supplier", active: true, category: "Electrical")
    selected_entry = @cables.group_suppliers.create!(supplier: manual, source: :search, selected: true)
    run = @project.ai_runs.create!(user: @buyer, kind: :supplier_suggestion, status: "completed",
                                   output: JSON.generate(valid_content.fetch("suggestions")))
    suggestion = @cables.group_suppliers.create!(supplier: @supplier, source: :ai, ai_suggested: true,
                                                 ai_reason: "Relevant electrical capability.", ai_run: run)

    get bidder_list_suppliers_project_path(@project)
    assert_response :success
    assert_select ".supplier-group__selected-list ##{ActionView::RecordIdentifier.dom_id(selected_entry, :selection)}"
    assert_select ".supplier-group__review-list ##{ActionView::RecordIdentifier.dom_id(suggestion, :selection)}"
    assert_select ".supplier-group__count--selected", text: /1 on the bidder list/
    assert_select ".supplier-group__count--review", text: /1 to review/
    assert_select ".supplier-selection__all-action.btn-ai", text: /AI Suggestion/
    assert_select "form[action=?] .supplier-group__ai-action.btn-outline-ai[title=?][aria-label=?]",
                  suggest_suppliers_project_item_group_path(@project, @cables),
                  "Regenerate AI suggestions for this group",
                  "Regenerate AI suggestions for this group: Electrical cables" do
      assert_select "i.fa-wand-magic-sparkles"
    end
    assert_select ".supplier-ai-badge[data-controller='popover']" \
                  "[data-popover-content-value*='Relevant electrical capability.']"
    assert_select ".supplier-recommendation__evidence:not([open]) > summary", text: /Details/
    assert selected_entry.search?

    patch shortlist_supplier_project_item_group_path(@project, @cables),
          params: { supplier_id: @supplier.id, selected: "true" }
    follow_redirect!
    assert_select ".supplier-group__selected-list ##{ActionView::RecordIdentifier.dom_id(suggestion, :selection)}"
    assert_select ".supplier-group__count--selected", text: /2 on the bidder list/
    assert_select "aside[aria-labelledby='draft-bidder-list-title']", text: /Electrical Power Supplier/

    patch shortlist_supplier_project_item_group_path(@project, @cables),
          params: { supplier_id: @supplier.id, selected: "false" }
    follow_redirect!
    assert_select ".supplier-group__review-list ##{ActionView::RecordIdentifier.dom_id(suggestion, :selection)}"
  end

  test "main supplier discovery action owns an accessible hidden activity notification" do
    get bidder_list_suppliers_project_path(@project)

    assert_response :success
    assert_select ".supplier-selection[data-controller='ai-activity']" do |sections|
      actions = sections.first["data-action"]
      assert_includes actions, "turbo:submit-start->ai-activity#start"
      assert_includes actions, "turbo:submit-end->ai-activity#finish"
      assert_includes actions, "turbo:before-visit@document->ai-activity#cancel"
      assert_includes actions, "turbo:before-cache@document->ai-activity#beforeCache"

      messages = JSON.parse(sections.first["data-ai-activity-messages-value"])
      assert_equal 7, messages.size
      assert_equal "Understanding your purchasing requirements...", messages.first
      assert_equal "Preparing your supplier recommendations...", messages.last
    end
    assert_select "form[data-ai-activity-target='form'][action=?]",
                  suggest_suppliers_for_all_project_item_groups_path(@project)
    assert_select ".supplier-group form[data-ai-activity-target='form']", count: 0
    assert_select ".ai-activity[hidden][aria-hidden='true'][data-ai-activity-target='notification']" do
      assert_select "img.ai-activity__mascot[src*='mascot/research'][width='144'][height='96'][alt='']"
      assert_select ".ai-activity__title", text: "Sagasu is finding potential suppliers"
      assert_select ".ai-activity__progress[role='progressbar'][aria-label='Supplier discovery in progress']"
    end
    assert_select "[role='status'][aria-live='polite'][data-ai-activity-target='announcement']"
  end

  test "V2 tags use authorized records while restricted explanations never enter the DOM" do
    @supplier.update!(erp_vendor_id: "ERP-UI-EVIDENCE", category: "Electrical")
    purchase = PurchaseHistory.create!(po_order: "UI-PO", po_position: "10",
                                       supplier_erp_vendor_id: @supplier.erp_vendor_id,
                                       description: "Power cable", price_unit: 1,
                                       status: :delivered, source_system: "SAP")
    certificate = Homologation.create!(supplier_erp_vendor_id: @supplier.erp_vendor_id,
                                       certificate_number: "UI-CERT", certificate_date: 1.month.ago.to_date,
                                       expiration_date: 10.days.from_now.to_date, certification_office: "BV",
                                       homologation_type: :full_goods, source_system: "PORTAL")
    content = valid_content
    content["suggestions"].first.merge!("purchase_history_ids" => [purchase.id],
                                        "homologation_ids" => [certificate.id],
                                        "limitations" => ["Confirm current availability."])
    run = @project.ai_runs.create!(user: @buyer, kind: :supplier_suggestion, status: "completed",
                                   output: JSON.generate(content.fetch("suggestions")))
    @cables.group_suppliers.create!(supplier: @supplier, source: :ai, ai_suggested: true,
                                    ai_reason: "Delivered power cable under UI-PO.", ai_run: run)

    get bidder_list_suppliers_project_path(@project)
    assert_select ".supplier-evidence-tag", text: /1 cited PO position/
    assert_select ".supplier-evidence-tag--positive", text: /1 delivered/
    assert_select ".supplier-evidence-tag--warning", text: /BV · Full-Goods · Expiring soon/
    assert_select ".supplier-recommendation__evidence", text: /UI-PO/
    assert_no_match(/scope match/i, response.body)

    base = User.create!(email: "restricted-ui@example.test", password: "test-password")
    base.user_roles.create!(role: :base)
    restricted_project = base.projects.create!(title: "Restricted evidence project")
    restricted_group = restricted_project.item_groups.create!(title: "Cables")
    restricted_run = restricted_project.ai_runs.create!(
      user: base, kind: :supplier_suggestion, status: "completed",
      output: JSON.generate(content.fetch("suggestions"))
    )
    restricted_group.group_suppliers.create!(supplier: @supplier, source: :ai, ai_suggested: true,
                                             ai_reason: "Delivered power cable under UI-PO.", ai_run: restricted_run)
    sign_in base
    get bidder_list_suppliers_project_path(restricted_project)
    assert_response :success
    assert_no_match "Delivered power cable under UI-PO.", response.body
    assert_no_match "Confirm current availability.", response.body
    assert_no_match "UI-PO", response.body
    assert_select ".supplier-ai-badge--restricted"
    assert_select ".supplier-recommendation__restricted", text: /unavailable with your current evidence permissions/
  end

  test "legacy catalog recommendation reason remains available" do
    run = @project.ai_runs.create!(
      user: @buyer, kind: :supplier_suggestion, status: "completed",
      output: JSON.generate([{ supplier_id: @supplier.id, reason: "Legacy catalog fit." }])
    )
    @cables.group_suppliers.create!(supplier: @supplier, source: :ai, ai_suggested: true,
                                    ai_reason: "Legacy catalog fit.", ai_run: run)

    get bidder_list_suppliers_project_path(@project)
    assert_select ".supplier-ai-badge[data-popover-content-value='Legacy catalog fit.']"
    assert_select ".supplier-recommendation__detail-reason", text: /Legacy catalog fit/
  end

  test "comparison workspace uses project authorization and project-scoped group lookup" do
    @cables.group_suppliers.create!(supplier: @supplier, source: :search, selected: true)
    get comparison_project_item_group_path(@project, @cables)
    assert_response :success
    assert_select "h1", text: /“#{@cables.title}”/
    assert_select ".supplier-comparison__table a[href=?]", supplier_path(@supplier),
                  text: /#{Regexp.escape(@supplier.name)}/
    assert_select "a[href=?]", bidder_list_suppliers_project_path(@project,
                                                                  anchor: "supplier_search_item_group_#{@cables.id}")

    outsider = User.create!(email: "comparison-outsider@example.test", password: "test-password")
    outsider.user_roles.create!(role: :base)
    sign_in outsider
    assert_raises(Pundit::NotAuthorizedError) do
      get comparison_project_item_group_path(@project, @cables)
    end

    outsider_project = outsider.projects.create!(title: "Other project")
    outsider_group = outsider_project.item_groups.create!(title: "Other group")
    sign_in outsider
    get comparison_project_item_group_path(outsider_project, @cables)
    assert_response :not_found
    assert outsider_group.persisted?
  end

  private

  def group_with_item(title, description)
    group = @project.item_groups.create!(title: title)
    group.items.create!(project: @project, description: description, quantity: 1, unit_of_measure: "EA")
    group
  end

  def valid_content
    { "suggestions" => [{ "supplier_id" => @supplier.id, "reason" => "Relevant electrical capability.",
                          "purchase_history_ids" => [], "homologation_ids" => [], "review_ids" => [],
                          "limitations" => ["Confirm capacity."] }] }
  end

  def with_ai_content(content)
    chat = Object.new
    chat.define_singleton_method(:model) { Struct.new(:id).new("test-model") }
    chat.define_singleton_method(:with_instructions) { |_value| self }
    chat.define_singleton_method(:with_schema) { |_value| self }
    chat.define_singleton_method(:ask) { |_value| Struct.new(:content).new(content) }
    original = AiClient.method(:chat)
    AiClient.define_singleton_method(:chat) { chat }
    yield
  ensure
    AiClient.define_singleton_method(:chat) { original.call }
  end
end
