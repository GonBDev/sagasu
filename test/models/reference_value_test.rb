require "test_helper"

class ReferenceValueTest < ActiveSupport::TestCase
  setup { @list = ReferenceList.create!(code: "UNITS_OF_MEASURE", name: "Units") }

  test "validates required fields unique scoped codes and nonnegative positions" do
    value = @list.reference_values.create!(code: "EA", label: "Each")
    assert value.active?
    assert_equal 0, value.position
    assert_equal({}, value.metadata)
    assert_not @list.reference_values.new(code: "EA", label: "Duplicate").valid?
    assert_not @list.reference_values.new(code: "KG", label: "", position: -1).valid?
  end

  test "code and parent assignment are immutable" do
    other = ReferenceList.create!(code: "OTHER", name: "Other")
    value = @list.reference_values.create!(code: "EA", label: "Each")
    assert_raises(ActiveRecord::ReadonlyAttributeError) { value.update!(code: "PC", reference_list: other) }
    assert_equal ["EA", @list.id], [value.reload.code, value.reference_list_id]
  end

  test "resolves codes and aliases case insensitively" do
    @list.reference_values.create!(code: "EA", label: "Each", metadata: { aliases: %w[each pcs] })
    assert_equal "EA", @list.reference_values.resolve_code(" PCS ")
    assert_equal "EA", @list.reference_values.resolve_code("ea")
    assert_nil @list.reference_values.resolve_code("unknown")
  end

  test "rejects aliases that conflict with another code or alias" do
    @list.reference_values.create!(code: "EA", label: "Each", metadata: { aliases: ["pieces"] })
    conflicting = @list.reference_values.new(code: "PC", label: "Piece", metadata: { aliases: ["ea"] })
    assert_not conflicting.valid?
    assert_includes conflicting.errors[:metadata].to_sentence, "conflict"
  end
end
