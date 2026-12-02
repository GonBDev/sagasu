require "test_helper"

class SupplierSuggesterTest < ActiveSupport::TestCase
  setup do
    @buyer = User.create!(email: "suggester-buyer@example.test", password: "test-password")
    @buyer.user_roles.create!(role: :buyer)
    project = @buyer.projects.create!(title: "Warehouse cabling")
    @group = project.item_groups.create!(title: "Cables")
    @group.items.create!(project: project, description: "Industrial electrical cable",
                         quantity: 10, unit_of_measure: "EA")
    @supplier = Supplier.create!(name: "Industrial Cable Supplier", active: true, erp_vendor_id: "ERP-SUGGEST")
    @purchase = PurchaseHistory.create!(po_order: "PO-SUGGEST", po_position: "10",
                                        supplier_erp_vendor_id: @supplier.erp_vendor_id,
                                        purchase_date: Date.current, description: "Industrial electrical cable",
                                        price_unit: 1, status: :delivered, source_system: "SAP")
  end

  test "accepts and returns a validated evidence-based response" do
    content = suggestion(purchase_history_ids: [@purchase.id], limitations: ["Confirm current availability."])

    result, input = with_ai_content(content) { SupplierSuggester.new(@group, user: @buyer).call }
    assert_equal "test-model", result.fetch(:model)
    assert_equal [@purchase.id], result.dig(:suggestions, 0, "purchase_history_ids")
    assert_includes input, "purchase_evidence"
    refute_includes input, "unit_price"
    assert_match "buyer decides", SupplierSuggester::INSTRUCTIONS
    assert_match "Full-Services-General", SupplierSuggester::INSTRUCTIONS
    assert_match "Full-Services-OnSite", SupplierSuggester::INSTRUCTIONS
    assert_match "exact ERP material matches", SupplierSuggester::INSTRUCTIONS
    assert_match "Missing ratings are neutral", SupplierSuggester::INSTRUCTIONS
    assert_match "must not override concerns", SupplierSuggester::INSTRUCTIONS
  end

  test "rejects fabricated and cross-supplier evidence identifiers" do
    other = Supplier.create!(name: "Other Cable Supplier", active: true, erp_vendor_id: "ERP-OTHER-SUGGEST")
    other_purchase = PurchaseHistory.create!(po_order: "PO-OTHER", po_position: "10",
                                             supplier_erp_vendor_id: other.erp_vendor_id,
                                             purchase_date: Date.current, description: "Industrial electrical cable",
                                             price_unit: 1, status: :delivered, source_system: "SAP")

    [999_999, other_purchase.id].each do |invalid_id|
      assert_raises SupplierSuggester::InvalidSuggestions do
        with_ai_content(suggestion(purchase_history_ids: [invalid_id])) do
          SupplierSuggester.new(@group, user: @buyer).call
        end
      end
    end
  end

  test "rejects malformed structured output and duplicate suppliers" do
    assert_raises SupplierSuggester::InvalidSuggestions do
      with_ai_content({ "suggestions" => [{ "supplier_id" => @supplier.id, "reason" => "Missing evidence keys" }] }) do
        SupplierSuggester.new(@group, user: @buyer).call
      end
    end

    duplicate = suggestion.fetch("suggestions").first
    assert_raises SupplierSuggester::InvalidSuggestions do
      with_ai_content({ "suggestions" => [duplicate, duplicate] }) do
        SupplierSuggester.new(@group, user: @buyer).call
      end
    end
  end

  private

  def suggestion(purchase_history_ids: [], homologation_ids: [], review_ids: [], limitations: [])
    { "suggestions" => [{ "supplier_id" => @supplier.id, "reason" => "Relevant cable capability.",
                          "purchase_history_ids" => purchase_history_ids, "homologation_ids" => homologation_ids,
                          "review_ids" => review_ids, "limitations" => limitations }] }
  end

  def with_ai_content(content)
    captured_input = nil
    chat = Object.new
    chat.define_singleton_method(:model) { Struct.new(:id).new("test-model") }
    chat.define_singleton_method(:with_instructions) { |_instructions| self }
    chat.define_singleton_method(:with_schema) { |_schema| self }
    chat.define_singleton_method(:ask) do |input|
      captured_input = input
      Struct.new(:content).new(content)
    end
    original = AiClient.method(:chat)
    AiClient.define_singleton_method(:chat) { chat }
    result = yield
    [result, captured_input]
  ensure
    AiClient.define_singleton_method(:chat) { original.call }
  end
end
