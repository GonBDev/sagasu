require "test_helper"

class ReferenceListTest < ActiveSupport::TestCase
  test "requires a unique normalized code and a name" do
    list = ReferenceList.create!(code: " currencies ", name: "Currencies")
    assert_equal "CURRENCIES", list.code
    assert_not ReferenceList.new(code: "CURRENCIES", name: "Other").valid?
    assert_not ReferenceList.new(code: "UNITS", name: "").valid?
  end

  test "code is immutable" do
    list = ReferenceList.create!(code: "CURRENCIES", name: "Currencies")
    assert_raises(ActiveRecord::ReadonlyAttributeError) { list.update!(code: "OTHER") }
    assert_equal "CURRENCIES", list.reload.code
  end

  test "values_for returns only active values in preferred then standard order" do
    list = ReferenceList.create!(code: "CURRENCIES", name: "Currencies")
    list.reference_values.create!(code: "ZZZ", label: "Z", position: 0)
    list.reference_values.create!(code: "BBB", label: "B", position: 2)
    list.reference_values.create!(code: "AAA", label: "A", position: 1)
    list.reference_values.create!(code: "CCC", label: "C", active: false)

    assert_equal %w[AAA BBB ZZZ], ReferenceList.codes_for("CURRENCIES")
  end
end
