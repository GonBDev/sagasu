require "test_helper"

class ItemGroupsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @buyer = User.create!(email: "grouping-buyer@example.test", password: "test-password")
    @buyer.user_roles.create!(role: :buyer)
    @project = @buyer.projects.create!(title: "Harbor electrical package", scope: "Electrical infrastructure")
    @first = material("Power cable")
    @second = material("Distribution panel", erp_material: nil)
    sign_in @buyer
  end

  test "mixed proposal preview and apply preserve existing metadata and add a new group atomically" do
    existing = @project.item_groups.create!(title: "Buyer cables", description: "Manual scope", ai_reason: "Older note")
    existing_material = material("Existing cable", group: existing)
    proposals = [
      proposal(existing.id, "AI attempted rename", [@first.id]),
      proposal(nil, "Distribution equipment", [@second.id])
    ]
    run = grouping_run(proposals, snapshots: [snapshot(existing)])

    get bidder_list_groups_project_path(@project, proposal_id: run.id)

    assert_response :success
    assert_select ".badge", text: "Add to existing group"
    assert_select "h4", text: existing.title
    assert_select "p", text: "Existing materials"
    assert_select "li", text: existing_material.description
    assert_select ".badge", text: "New group"
    assert_select "h4", text: "Distribution equipment"

    assert_difference -> { @project.item_groups.count }, 1 do
      post apply_proposal_project_item_groups_path(@project), params: { proposal_id: run.id }
    end

    assert_redirected_to bidder_list_groups_project_path(@project)
    assert_equal existing, @first.reload.item_group
    created = @project.item_groups.find_by!(title: "Distribution equipment")
    assert_equal created, @second.reload.item_group
    existing.reload
    assert_equal ["Buyer cables", "Manual scope", "Older note"],
                 existing.attributes.values_at("title", "description", "ai_reason")
    assert run.reload.status == "applied"
  end

  test "changed existing group title or composition invalidates the complete proposal" do
    existing = @project.item_groups.create!(title: "Buyer cables", description: "Manual scope")
    material("Existing cable", group: existing)
    proposals = [proposal(existing.id, existing.title, [@first.id]), proposal(nil, "Panels", [@second.id])]
    run = grouping_run(proposals, snapshots: [snapshot(existing)])
    existing.update!(title: "Buyer renamed cables")

    assert_no_difference -> { @project.item_groups.count } do
      post apply_proposal_project_item_groups_path(@project), params: { proposal_id: run.id }
    end
    assert_equal "The material groups changed. Generate a new proposal.", flash[:alert]
    assert_nil @first.reload.item_group_id
    assert_nil @second.reload.item_group_id
    assert run.reload.status == "completed"

    existing.update!(title: "Buyer cables")
    description_run = grouping_run(proposals, snapshots: [snapshot(existing)])
    existing.update!(description: "Buyer revised scope")

    post apply_proposal_project_item_groups_path(@project), params: { proposal_id: description_run.id }
    assert_equal "The material groups changed. Generate a new proposal.", flash[:alert]
    assert_nil @first.reload.item_group_id

    existing.update!(description: "Manual scope")
    composition_run = grouping_run(proposals, snapshots: [snapshot(existing)])
    added_later = material("Buyer-added context")
    added_later.update!(item_group: existing)

    post apply_proposal_project_item_groups_path(@project), params: { proposal_id: composition_run.id }
    assert_equal "The material groups changed. Generate a new proposal.", flash[:alert]
    assert_nil @first.reload.item_group_id
    assert_nil @second.reload.item_group_id
  end

  test "a target protected after preview is rejected without changing downstream work" do
    existing = @project.item_groups.create!(title: "Buyer cables")
    material("Existing cable", group: existing)
    run = grouping_run([proposal(existing.id, existing.title, [@first.id, @second.id])],
                       snapshots: [snapshot(existing)])
    supplier = Supplier.create!(name: "Protected supplier", active: true)
    selection = existing.group_suppliers.create!(supplier:, source: :search, selected: true)

    post apply_proposal_project_item_groups_path(@project), params: { proposal_id: run.id }

    assert_equal "The material groups changed. Generate a new proposal.", flash[:alert]
    assert_nil @first.reload.item_group_id
    assert_nil @second.reload.item_group_id
    assert selection.reload.selected?
  end

  test "a database failure rolls back every part of a mixed proposal" do
    existing = @project.item_groups.create!(title: "Buyer cables")
    material("Existing cable", group: existing)
    proposals = [
      proposal(existing.id, existing.title, [@first.id]),
      proposal(nil, "Distribution equipment", [@second.id])
    ]
    run = grouping_run(proposals, snapshots: [snapshot(existing)])
    blocked_id = @second.id
    callback = lambda do
      throw :abort if id == blocked_id && will_save_change_to_item_group_id?
    end
    Item.set_callback(:update, :before, callback)

    assert_no_difference -> { @project.item_groups.count } do
      post apply_proposal_project_item_groups_path(@project), params: { proposal_id: run.id }
    end

    assert_equal "Could not apply the suggested groups.", flash[:alert]
    assert_nil @first.reload.item_group_id
    assert_nil @second.reload.item_group_id
    assert run.reload.status == "completed"
  ensure
    Item.skip_callback(:update, :before, callback) if callback
  end

  test "historical proposals without existing_group_id remain applicable as new groups" do
    legacy = [{ "title" => "Legacy package", "rationale" => "Historical proposal",
                "item_ids" => [@first.id, @second.id] }]
    run = grouping_run(legacy, legacy: true)

    post apply_proposal_project_item_groups_path(@project), params: { proposal_id: run.id }

    group = @project.item_groups.find_by!(title: "Legacy package")
    assert_equal [group.id, group.id], [@first.reload.item_group_id, @second.reload.item_group_id]
    assert run.reload.status == "applied"
  end

  test "single-group action creates one complete non-AI group without deleting materials" do
    original_ids = @project.items.order(:id).pluck(:id)

    assert_no_difference "AiRun.count" do
      assert_no_difference "Item.count" do
        without_ai_calls { post consolidate_project_item_groups_path(@project) }
      end
    end

    group = @project.item_groups.one? && @project.item_groups.first
    assert group
    assert_equal @project.title, group.title
    assert_equal @project.scope, group.description
    assert_nil group.ai_reason
    assert_equal original_ids, group.items.order(:id).pluck(:id)
  end

  test "a protected already-complete single group is an idempotent no-op" do
    group = @project.item_groups.create!(title: "Preserved", description: "Buyer metadata", ai_reason: "Historical")
    @project.items.update_all(item_group_id: group.id)
    supplier = Supplier.create!(name: "Existing bidder", active: true)
    selection = group.group_suppliers.create!(supplier:, source: :search, selected: true)

    assert_no_difference ["ItemGroup.count", "AiRun.count", "Item.count"] do
      post consolidate_project_item_groups_path(@project)
    end

    assert_equal ["Preserved", "Buyer metadata", "Historical"],
                 group.reload.attributes.values_at("title", "description", "ai_reason")
    assert selection.reload.selected?
    assert_equal "All project materials are already in one purchasing group.", flash[:notice]
  end

  test "an incomplete single group is reused without changing its metadata" do
    group = @project.item_groups.create!(title: "Buyer package", description: "Manual description",
                                         ai_reason: "History")
    @first.update!(item_group: group)

    assert_no_difference ["ItemGroup.count", "Item.count", "AiRun.count"] do
      post consolidate_project_item_groups_path(@project)
    end

    assert_equal group, @second.reload.item_group
    assert_equal ["Buyer package", "Manual description", "History"],
                 group.reload.attributes.values_at("title", "description", "ai_reason")
  end

  test "safe consolidation retains the deterministically oldest group and removes only empty groups" do
    oldest = @project.item_groups.create!(title: "Oldest", description: "Keep me", created_at: 2.days.ago)
    newer = @project.item_groups.create!(title: "Newer", created_at: 1.day.ago)
    @first.update!(item_group: newer)
    extra = material("Non-catalog material", group: oldest, erp_material: nil)
    original_item_ids = @project.items.order(:id).pluck(:id)

    assert_difference -> { @project.item_groups.count }, -1 do
      assert_no_difference "Item.count" do
        post consolidate_project_item_groups_path(@project)
      end
    end

    assert_equal oldest, @project.item_groups.first
    assert_equal "Keep me", oldest.reload.description
    assert_equal original_item_ids, oldest.items.order(:id).pluck(:id)
    assert_nil extra.reload.erp_material
    assert_not ItemGroup.exists?(newer.id)
  end

  test "consolidation blocks downstream work and transaction failures roll back assignments" do
    oldest = @project.item_groups.create!(title: "Oldest")
    newer = @project.item_groups.create!(title: "Newer")
    @first.update!(item_group: newer)
    supplier = Supplier.create!(name: "Protected supplier", active: true)
    selection = oldest.group_suppliers.create!(supplier:, source: :ai, ai_suggested: true)

    post consolidate_project_item_groups_path(@project)
    assert_equal "Materials cannot be consolidated while a group has supplier or bidder-list work.", flash[:alert]
    assert_equal newer, @first.reload.item_group
    assert selection.reload.persisted?
    assert ItemGroup.exists?(newer.id)

    selection.destroy!
    callback = -> { throw :abort if title == "Newer" }
    ItemGroup.set_callback(:destroy, :before, callback)
    post consolidate_project_item_groups_path(@project)
    assert_equal "Could not consolidate the material groups.", flash[:alert]
    assert_equal newer, @first.reload.item_group
    assert ItemGroup.exists?(newer.id)
  ensure
    ItemGroup.skip_callback(:destroy, :before, callback) if callback
  end

  test "empty locked and foreign projects cannot be consolidated" do
    empty_project = @buyer.projects.create!(title: "Empty")
    post consolidate_project_item_groups_path(empty_project)
    assert_equal "Add materials before creating a purchasing group.", flash[:alert]
    assert_empty empty_project.item_groups

    @project.approved!
    assert_raises(Pundit::NotAuthorizedError) { post consolidate_project_item_groups_path(@project) }

    outsider = User.create!(email: "grouping-outsider@example.test", password: "test-password")
    outsider.user_roles.create!(role: :buyer)
    sign_in outsider
    post consolidate_project_item_groups_path(@project)
    assert_response :not_found
  end

  test "locked and unauthorized users cannot apply grouping proposals" do
    run = grouping_run([proposal(nil, "Package", [@first.id, @second.id])])
    @project.approved!

    assert_raises(Pundit::NotAuthorizedError) do
      post apply_proposal_project_item_groups_path(@project), params: { proposal_id: run.id }
    end
    assert_nil @first.reload.item_group_id

    outsider = User.create!(email: "proposal-outsider@example.test", password: "test-password")
    outsider.user_roles.create!(role: :buyer)
    sign_in outsider
    post apply_proposal_project_item_groups_path(@project), params: { proposal_id: run.id }
    assert_response :not_found
    assert_nil @second.reload.item_group_id
  end

  test "groups UI places deterministic action before AI and scopes activity to AI generation only" do
    @project.item_groups.create!(title: "Existing empty strategy")
    run = grouping_run([proposal(nil, "Preview package", [@first.id, @second.id])])

    get bidder_list_groups_project_path(@project, proposal_id: run.id)

    assert_response :success
    assert_select "[data-controller='ai-activity']" do |sections|
      grouping = sections.find do |section|
        section["data-ai-activity-start-announcement-value"]&.include?("organizing")
      end
      assert grouping
      messages = JSON.parse(grouping["data-ai-activity-messages-value"])
      assert_equal "Analyzing your purchasing requirements...", messages.first
      assert_equal "Preparing your grouping proposal...", messages.last
    end
    ai_path = propose_project_item_groups_path(@project)
    single_path = consolidate_project_item_groups_path(@project)
    assert_select "form[action=?][data-ai-activity-target='form']", ai_path
    assert_select "form[action=?] button", single_path, text: /1 single group/
    assert_select "form[action=?][data-ai-activity-target]", single_path, count: 0
    assert_select "form[action=?][data-turbo-confirm]", single_path
    action_order = css_select(".material-grouping__actions form").map { |form| form["action"] }
    assert_operator action_order.index(single_path), :<, action_order.index(ai_path)
    assert_select ".ai-activity__title", text: "Sagasu is organizing your materials"
    assert_select ".ai-activity__description", text: /commercially efficient purchasing packages/
    assert_select "img.ai-activity__mascot[src*='mascot/research']"
    assert_select "form[action=?][data-ai-activity-target]", apply_proposal_project_item_groups_path(@project), count: 0
  end

  test "bulk supplier generation retries only the affected group and persists validated results atomically" do
    cables = @project.item_groups.create!(title: "Power cables")
    panels = @project.item_groups.create!(title: "Distribution panels")
    @first.update!(item_group: cables)
    @second.update!(item_group: panels)
    supplier = Supplier.create!(name: "Power cable distribution panel supplier", active: true)
    attempts = Hash.new(0)
    chat_calls = 0

    with_supplier_ai_factory(lambda do
      chat_calls += 1
      supplier_chat(supplier, attempts) do |group_title, attempt|
        suggestion = supplier_suggestion(supplier)
        group_title == cables.title && attempt == 1 ? [suggestion, suggestion] : [suggestion]
      end
    end) do
      assert_difference "AiRun.supplier_suggestion.count", 2 do
        post suggest_suppliers_for_all_project_item_groups_path(@project)
      end
    end

    assert_redirected_to bidder_list_suppliers_project_path(@project)
    assert_equal 2, attempts.fetch(cables.title)
    assert_equal 1, attempts.fetch(panels.title)
    assert_equal 2, chat_calls, "each group should retain one resolved chat across its attempts"
    assert_equal 2, GroupSupplier.where(item_group: [cables, panels], supplier:).count
  end

  test "failed corrective retry preserves prior group results and existing bidder selections" do
    cables = @project.item_groups.create!(title: "Power cables")
    panels = @project.item_groups.create!(title: "Distribution panels")
    @first.update!(item_group: cables)
    @second.update!(item_group: panels)
    supplier = Supplier.create!(name: "Power cable distribution panel supplier", active: true)
    selection = cables.group_suppliers.create!(supplier:, source: :search, selected: true)
    attempts = Hash.new(0)

    with_supplier_ai_factory(lambda do
      supplier_chat(supplier, attempts) do |group_title, _attempt|
        suggestion = supplier_suggestion(supplier)
        group_title == panels.title ? [suggestion, suggestion] : [suggestion]
      end
    end) do
      assert_no_difference ["AiRun.count", "GroupSupplier.count"] do
        post suggest_suppliers_for_all_project_item_groups_path(@project)
      end
    end

    assert_redirected_to bidder_list_suppliers_project_path(@project)
    assert_equal 1, attempts.fetch(cables.title), "the previously valid group must not be regenerated"
    assert_equal 2, attempts.fetch(panels.title)
    assert_equal "The AI returned duplicate supplier suggestions.", flash[:alert]
    selection.reload
    assert selection.selected?
    assert selection.search?
    assert_not selection.ai_suggested?
  end

  test "AI regeneration preserves selected declined hidden and neutral buyer decisions" do
    group = @project.item_groups.create!(title: "Electrical suppliers")
    @first.update!(item_group: group)
    suppliers = %w[Selected Declined Hidden Neutral].map do |state|
      Supplier.create!(name: "#{state} electrical supplier", active: true)
    end
    selected = group.group_suppliers.create!(supplier: suppliers[0], source: :search, selected: true)
    declined = group.group_suppliers.create!(supplier: suppliers[1], source: :ai, ai_suggested: true,
                                             feedback_reason: GroupSupplier::BUYER_DECLINE_FEEDBACK)
    hidden = group.group_suppliers.create!(supplier: suppliers[2], source: :ai, ai_suggested: true,
                                           feedback_reason: GroupSupplier::COMPARISON_DECLINE_FEEDBACK)
    neutral = group.group_suppliers.create!(supplier: suppliers[3], source: :search)
    suggestions = suppliers.map { |supplier| supplier_suggestion(supplier) }

    with_supplier_ai_factory(-> { fixed_supplier_chat(suggestions) }) do
      post suggest_suppliers_project_item_group_path(@project, group)
    end

    assert_redirected_to bidder_list_suppliers_project_path(@project)
    assert selected.reload.selected?
    assert_nil selected.feedback_reason
    assert selected.search?
    assert declined.reload.visible_declined?
    assert_equal GroupSupplier::BUYER_DECLINE_FEEDBACK, declined.feedback_reason
    assert hidden.reload.declined?
    assert_equal GroupSupplier::COMPARISON_DECLINE_FEEDBACK, hidden.feedback_reason
    assert_not neutral.reload.selected?
    assert_nil neutral.feedback_reason
    assert neutral.search?
    assert [selected, declined, hidden, neutral].all?(&:ai_suggested?)
  end

  private

  def supplier_suggestion(supplier)
    {
      "supplier_id" => supplier.id,
      "reason" => "Relevant electrical supply capability.",
      "purchase_history_ids" => [],
      "homologation_ids" => [],
      "review_ids" => [],
      "limitations" => ["Confirm current availability."]
    }
  end

  def supplier_chat(_supplier, attempts)
    chat = Object.new
    chat.define_singleton_method(:model) { Struct.new(:id).new("test-model") }
    chat.define_singleton_method(:with_instructions) { |_instructions| self }
    chat.define_singleton_method(:with_schema) { |_schema| self }
    chat.define_singleton_method(:ask) do |payload|
      group_title = JSON.parse(payload).dig("requirements", "group_title")
      attempts[group_title] += 1
      suggestions = yield(group_title, attempts[group_title])
      Struct.new(:content).new({ "suggestions" => suggestions })
    end
    chat
  end

  def fixed_supplier_chat(suggestions)
    chat = Object.new
    chat.define_singleton_method(:model) { Struct.new(:id).new("test-model") }
    chat.define_singleton_method(:with_instructions) { |_instructions| self }
    chat.define_singleton_method(:with_schema) { |_schema| self }
    chat.define_singleton_method(:ask) { |_payload| Struct.new(:content).new({ "suggestions" => suggestions }) }
    chat
  end

  def with_supplier_ai_factory(factory)
    original = AiClient.method(:chat)
    AiClient.define_singleton_method(:chat) { factory.call }
    yield
  ensure
    AiClient.define_singleton_method(:chat) { original.call } if original
  end

  def material(description, group: nil, erp_material: "MAT-#{SecureRandom.hex(4)}")
    @project.items.create!(description:, quantity: 1, unit_of_measure: "EA", item_group: group, erp_material:)
  end

  def proposal(existing_group_id, title, item_ids)
    {
      "existing_group_id" => existing_group_id,
      "title" => title,
      "rationale" => "Commercial purchasing rationale.",
      "item_ids" => item_ids
    }
  end

  def snapshot(group)
    {
      "id" => group.id,
      "title" => group.title,
      "description" => group.description,
      "ai_reason" => group.ai_reason,
      "item_ids" => group.items.order(:id).pluck(:id)
    }
  end

  def grouping_run(groups, snapshots: [], legacy: false)
    output = legacy ? groups : { "groups" => groups, "context_snapshot" => { "existing_groups" => snapshots } }
    @project.ai_runs.create!(user: @buyer, kind: :grouping, model: "test-model",
                             prompt: ItemGrouper::INSTRUCTIONS, output: JSON.generate(output), status: "completed")
  end

  def without_ai_calls
    original = AiClient.method(:chat)
    AiClient.define_singleton_method(:chat) { raise "AI must not be called" }
    yield
  ensure
    AiClient.define_singleton_method(:chat) { |*args, **kwargs| original.call(*args, **kwargs) } if original
  end
end
