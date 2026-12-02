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
