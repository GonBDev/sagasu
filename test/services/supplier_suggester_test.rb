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
    assert_match "Each supplier_id may appear at most once", SupplierSuggester::INSTRUCTIONS
    assert_match "Never repeat suppliers", SupplierSuggester::INSTRUCTIONS
  end

  test "valid fewer-than-maximum recommendations succeed without retry" do
    result, requests, chat_calls = with_ai_contents({ "suggestions" => [] }) do
      SupplierSuggester.new(@group, user: @buyer).call
    end

    assert_empty result.fetch(:suggestions)
    assert_equal 1, requests.size
    assert_equal 1, chat_calls.call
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

  test "rejects malformed structured output without retry" do
    assert_raises SupplierSuggester::InvalidSuggestions do
      with_ai_content({ "suggestions" => [{ "supplier_id" => @supplier.id, "reason" => "Missing evidence keys" }] }) do
        SupplierSuggester.new(@group, user: @buyer).call
      end
    end
  end

  test "duplicate-only response retries once with the same context and corrective instructions" do
    duplicate = suggestion.fetch("suggestions").first
    corrected = suggestion(limitations: ["Confirm availability."])

    result, requests, chat_calls = with_ai_contents(
      { "suggestions" => [duplicate, duplicate] }, corrected
    ) { SupplierSuggester.new(@group, user: @buyer).call }

    assert_equal corrected.fetch("suggestions"), result.fetch(:suggestions)
    assert_equal "test-model", result.fetch(:model)
    assert_equal 2, requests.size
    assert_equal 1, chat_calls.call, "the retry must retain the same resolved chat, provider, and model"
    assert_equal requests.first.fetch(:payload), requests.second.fetch(:payload)
    assert_equal SupplierSuggester::SCHEMA, requests.first.fetch(:schema)
    assert_equal SupplierSuggester::SCHEMA, requests.second.fetch(:schema)
    assert_equal SupplierSuggester::INSTRUCTIONS, requests.first.fetch(:instructions)
    assert_includes requests.second.fetch(:instructions), SupplierSuggester::DUPLICATE_CORRECTION_INSTRUCTIONS.strip
    assert_includes requests.second.fetch(:payload), '"candidates"'
  end

  test "repeated duplicate response stops after exactly two attempts" do
    duplicate = suggestion.fetch("suggestions").first
    duplicate_response = { "suggestions" => [duplicate, duplicate] }
    requests = []

    error = assert_raises SupplierSuggester::DuplicateSuggestions do
      with_ai_contents(duplicate_response, duplicate_response) do |captured_requests|
        requests = captured_requests
        SupplierSuggester.new(@group, user: @buyer).call
      end
    end

    assert_equal "The AI returned duplicate supplier suggestions.", error.message
    assert_equal 2, requests.size
  end

  test "duplicates mixed with another validation failure do not retry" do
    invalid = suggestion.fetch("suggestions").first.merge("supplier_id" => 999_999)
    response = { "suggestions" => [invalid, invalid] }
    requests = []

    error = assert_raises SupplierSuggester::InvalidSuggestions do
      with_ai_contents(response, suggestion) do |captured_requests|
        requests = captured_requests
        SupplierSuggester.new(@group, user: @buyer).call
      end
    end

    assert_not_instance_of SupplierSuggester::DuplicateSuggestions, error
    assert_equal 1, requests.size
  end

  private

  def suggestion(purchase_history_ids: [], homologation_ids: [], review_ids: [], limitations: [])
    { "suggestions" => [{ "supplier_id" => @supplier.id, "reason" => "Relevant cable capability.",
                          "purchase_history_ids" => purchase_history_ids, "homologation_ids" => homologation_ids,
                          "review_ids" => review_ids, "limitations" => limitations }] }
  end

  def with_ai_content(content, &block)
    result, requests, = with_ai_contents(content, &block)
    [result, requests.sole.fetch(:payload)]
  end

  def with_ai_contents(*contents)
    requests = []
    chat_calls = 0
    responses = contents.dup
    chat = Object.new
    chat.define_singleton_method(:model) { Struct.new(:id).new("test-model") }
    chat.define_singleton_method(:with_instructions) do |instructions|
      @current_instructions = instructions
      self
    end
    chat.define_singleton_method(:with_schema) do |schema|
      @current_schema = schema
      self
    end
    chat.define_singleton_method(:ask) do |input|
      requests << { payload: input, instructions: @current_instructions, schema: @current_schema }
      Struct.new(:content).new(responses.fetch(requests.size - 1))
    end
    original = AiClient.method(:chat)
    AiClient.define_singleton_method(:chat) do
      chat_calls += 1
      chat
    end
    result = yield(requests)
    [result, requests, -> { chat_calls }]
  ensure
    AiClient.define_singleton_method(:chat) { original.call }
  end
end
