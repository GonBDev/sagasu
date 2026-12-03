require "test_helper"

class ItemGrouperTest < ActiveSupport::TestCase
  setup do
    @owner = User.create!(email: "item-grouper@example.test", password: "test-password")
    @project = @owner.projects.create!(title: "Harbor electrical package")
    @first = material("Power cable")
    @second = material("Distribution panel")
  end

  test "commercial instructions distinguish context eligible groups and assignable materials" do
    instructions = ItemGrouper::INSTRUCTIONS

    assert_includes instructions, "smallest practical number of commercially coherent"
    assert_includes instructions, "guidance, not mandatory classification rules"
    assert_includes instructions, "marked eligible_for_additions"
    assert_match(/marked ineligible remain context\s+only/, instructions)
    assert_includes instructions, "Only materials in ungrouped_materials are eligible"
    assert_includes instructions, "free to propose a new commercially"
  end

  test "initial grouping sends a structured payload and does not mutate materials" do
    content = response(group(nil, "Electrical package", [@first.id, @second.id]))

    result, request = with_ai_response(content) { ItemGrouper.new(@project).call }

    assert_empty request.fetch("existing_groups")
    assert_equal [@first.id, @second.id], request.fetch("ungrouped_materials").pluck("id")
    assert_nil result.fetch(:groups).first.fetch("existing_group_id")
    assert_empty result.fetch(:context_snapshot).fetch("existing_groups")
    assert_nil @first.reload.item_group_id
    assert_nil @second.reload.item_group_id
    assert_empty @project.item_groups
  end

  test "mocked Kagoshima-style proposal consolidates eight materials into two commercial packages" do
    materials = [@first, @second]
    materials.push(
      material("Marine-grade flexible power cable"),
      material("Shielded control cable"),
      material("Custom motor control center"),
      material("Molded case circuit breaker"),
      material("Industrial weatherproof enclosure"),
      material("Custom LV distribution panel")
    )
    content = response(
      group(nil, "Power & Control Cables", materials.first(4).map(&:id)),
      group(nil, "Electrical Distribution Equipment", materials.last(4).map(&:id))
    )

    result, = with_ai_response(content) { ItemGrouper.new(@project).call }

    assert_equal([4, 4], result.fetch(:groups).map { |entry| entry.fetch("item_ids").size })
    assert_equal materials.map(&:id).sort,
                 result.fetch(:groups).flat_map { |entry| entry.fetch("item_ids") }.sort
    assert(materials.all? { |material| material.reload.item_group_id.nil? })
  end

  test "existing and protected groups remain context while only eligible targets are accepted" do
    eligible = @project.item_groups.create!(title: "Buyer cable strategy", description: "Marine cables")
    existing = material("Existing cable", group: eligible)
    protected_group = @project.item_groups.create!(title: "Protected panels")
    material("Existing panel", group: protected_group)
    supplier = Supplier.create!(name: "Selected supplier", active: true)
    protected_group.group_suppliers.create!(supplier:, source: :search, selected: true)
    content = response(group(eligible.id, "Untrusted replacement title", [@first.id, @second.id]))

    result, request = with_ai_response(content) { ItemGrouper.new(@project).call }

    contexts = request.fetch("existing_groups").index_by { |entry| entry.fetch("id") }
    assert contexts.fetch(eligible.id).fetch("eligible_for_additions")
    assert_not contexts.fetch(protected_group.id).fetch("eligible_for_additions")
    assert_equal [existing.id], contexts.fetch(eligible.id).fetch("materials").pluck("id")
    proposal = result.fetch(:groups).first
    assert_equal eligible.id, proposal.fetch("existing_group_id")
    assert_equal eligible.title, proposal.fetch("title")
    snapshot = result.fetch(:context_snapshot).fetch("existing_groups").first
    assert_equal eligible.attributes.values_at("id", "title", "description", "ai_reason"),
                 snapshot.values_at("id", "title", "description", "ai_reason")
    assert_equal [existing.id], snapshot.fetch("item_ids")

    protected_content = response(group(protected_group.id, protected_group.title, [@first.id, @second.id]))
    assert_raises(ItemGrouper::InvalidProposal) do
      with_ai_response(protected_content) { ItemGrouper.new(@project).call }
    end
  end

  test "subsequent requests read the latest buyer grouping state" do
    existing_group = @project.item_groups.create!(title: "Original strategy")
    grouped = material("Existing cable", group: existing_group)
    content = response(group(nil, "New package", [@first.id, @second.id]))

    _result, first_request = with_ai_response(content) { ItemGrouper.new(@project).call }
    existing_group.update!(title: "Buyer revised strategy")
    grouped.update!(description: "Buyer revised cable")
    _result, second_request = with_ai_response(content) { ItemGrouper.new(@project).call }

    assert_equal "Original strategy", first_request.dig("existing_groups", 0, "title")
    assert_equal "Buyer revised strategy", second_request.dig("existing_groups", 0, "title")
    assert_equal "Buyer revised cable", second_request.dig("existing_groups", 0, "materials", 0, "description")
  end

  test "invalid target references and duplicate targets are rejected" do
    eligible = @project.item_groups.create!(title: "Eligible")
    foreign = @owner.projects.create!(title: "Other project").item_groups.create!(title: "Foreign")

    [999_999, foreign.id].each do |target_id|
      content = response(group(target_id, "Invalid", [@first.id, @second.id]))
      assert_raises(ItemGrouper::InvalidProposal) do
        with_ai_response(content) { ItemGrouper.new(@project).call }
      end
    end

    duplicate_target = response(
      group(eligible.id, eligible.title, [@first.id]),
      group(eligible.id, eligible.title, [@second.id])
    )
    assert_raises(ItemGrouper::InvalidProposal) do
      with_ai_response(duplicate_target) { ItemGrouper.new(@project).call }
    end
  end

  test "missing duplicated foreign and already grouped materials are rejected" do
    existing_group = @project.item_groups.create!(title: "Existing")
    grouped = material("Already grouped", group: existing_group)
    invalid_responses = [
      response(group(nil, "Missing", [@first.id])),
      response(group(nil, "Duplicate", [@first.id, @first.id, @second.id])),
      response(group(nil, "Foreign", [@first.id, @second.id, 999_999])),
      response(group(nil, "Already grouped", [@first.id, @second.id, grouped.id])),
      { "groups" => [{ "title" => "Legacy response", "rationale" => "Missing target key",
                       "item_ids" => [@first.id, @second.id] }] }
    ]

    invalid_responses.each do |content|
      assert_raises(ItemGrouper::InvalidProposal) do
        with_ai_response(content) { ItemGrouper.new(@project).call }
      end
    end
  end

  test "no ungrouped materials preserves NoMaterials without calling AI" do
    existing_group = @project.item_groups.create!(title: "Complete")
    @project.items.update_all(item_group_id: existing_group.id)

    without_ai_calls { assert_raises(ItemGrouper::NoMaterials) { ItemGrouper.new(@project).call } }
  end

  private

  def material(description, group: nil)
    @project.items.create!(description:, quantity: 1, unit_of_measure: "EA", item_group: group)
  end

  def group(existing_group_id, title, item_ids)
    {
      "existing_group_id" => existing_group_id,
      "title" => title,
      "rationale" => "Commercially coherent purchasing package.",
      "item_ids" => item_ids
    }
  end

  def response(*groups)
    { "groups" => groups }
  end

  def with_ai_response(content, &block)
    captured = {}
    chat = Object.new
    chat.define_singleton_method(:model) { Struct.new(:id).new("test-model") }
    chat.define_singleton_method(:with_instructions) do |instructions|
      captured[:instructions] = instructions
      self
    end
    chat.define_singleton_method(:with_schema) do |schema|
      captured[:schema] = schema
      self
    end
    chat.define_singleton_method(:ask) do |payload|
      captured[:request] = JSON.parse(payload)
      Struct.new(:content).new(content)
    end

    original = AiClient.method(:chat)
    AiClient.define_singleton_method(:chat) { chat }
    result = block.call
    [result, captured.fetch(:request)]
  ensure
    AiClient.define_singleton_method(:chat) { |*args, **kwargs| original.call(*args, **kwargs) } if original
  end

  def without_ai_calls
    original = AiClient.method(:chat)
    AiClient.define_singleton_method(:chat) { raise "AI should not be called" }
    yield
  ensure
    AiClient.define_singleton_method(:chat) { |*args, **kwargs| original.call(*args, **kwargs) } if original
  end
end
