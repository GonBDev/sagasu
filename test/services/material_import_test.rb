require "test_helper"

class MaterialImportTest < ActiveSupport::TestCase
  setup do
    list = ReferenceList.create!(code: "UNITS_OF_MEASURE", name: "Units")
    list.reference_values.create!(code: "EA", label: "Each", metadata: { aliases: %w[each pcs] })
    list.reference_values.create!(code: "M2", label: "Square meter", metadata: { aliases: ["m²"] })
    list.reference_values.create!(code: "OLD", label: "Old", active: false)
  end

  test "normalizes recognized aliases to canonical codes" do
    result = MaterialImport.parse("Bolts; 10; pcs\nFlooring; 5; m²")
    assert result.valid?
    assert_equal %w[EA M2], result.rows.pluck(:unit_of_measure)
  end

  test "flags unknown and inactive units for review" do
    assert_match(/unknown or inactive/, MaterialImport.parse("Bolts; 10; mystery").errors.first)
    assert_match(/unknown or inactive/, MaterialImport.parse("Bolts; 10; OLD").errors.first)
  end
end
