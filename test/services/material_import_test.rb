require "test_helper"

class MaterialImportTest < ActiveSupport::TestCase
  setup do
    list = ReferenceList.create!(code: "UNITS_OF_MEASURE", name: "Units")
    list.reference_values.create!(code: "EA", label: "Each", metadata: { aliases: %w[each pcs] })
    list.reference_values.create!(code: "M", label: "Meter")
    list.reference_values.create!(code: "M2", label: "Square meter", metadata: { aliases: ["m²"] })
    list.reference_values.create!(code: "OLD", label: "Old", active: false)
  end

  test "normalizes recognized aliases to canonical codes" do
    result = MaterialImport.parse("Bolts; 10; pcs\nFlooring; 5; m²")
    assert result.valid?
    assert_equal %w[EA M2], result.rows.pluck(:unit_of_measure)
    assert_equal [nil, nil], result.rows.pluck(:erp_material)
  end

  test "preserves ERP material strings and normalizes non-catalog markers" do
    result = MaterialImport.parse(<<~MATERIALS)
      001000;Power cable, 0.6/1 kV;12,000;EA
      AB-120;Control cable;5.5;EA
      New;Custom panel;12;EA
      ;Custom enclosure;24;EA
    MATERIALS

    assert result.valid?, result.errors.to_sentence
    assert_equal ["001000", "AB-120", nil, nil], result.rows.pluck(:erp_material)
    assert_equal [12_000, 5.5, 12, 24], result.rows.pluck(:quantity).map(&:to_f)
  end

  test "accepts spreadsheet and pipe-delimited lists with recognized headers" do
    spreadsheet = <<~MATERIALS
      ERP material\tMaterial\tQuantity\tUnit
      10002001\tPower cable, 0.6/1 kV, 4C × 95 mm²\t12,000\tEA
      nEw\tCustom LV distribution panel\t12\tEA
    MATERIALS
    result = MaterialImport.parse(spreadsheet)

    assert result.valid?, result.errors.to_sentence
    assert_equal ["10002001", nil], result.rows.pluck(:erp_material)
    assert_equal ["Power cable, 0.6/1 kV, 4C × 95 mm²", "Custom LV distribution panel"],
                 result.rows.pluck(:description)

    pipe_list = <<~MATERIALS
      ERP material | Material | Quantity | Unit
      ------------ | -------- | -------- | ----
      10002002 | Power cable, 0.6/1 kV, 4C × 240 mm² | 5,000 | EA
    MATERIALS
    pipe_result = MaterialImport.parse(pipe_list)
    assert pipe_result.valid?, pipe_result.errors.to_sentence
    assert_equal "10002002", pipe_result.rows.first.fetch(:erp_material)
    assert_equal 5_000, pipe_result.rows.first.fetch(:quantity)
  end

  test "parses the eight-row enterprise acceptance material list in order" do
    result = MaterialImport.parse(<<~MATERIALS)
      ERP material | Material | Quantity | Unit
      10002001 | Power cable, 0.6/1 kV, 4C × 95 mm² | 12,000 | M
      New | Custom LV distribution panel, per Engineering drawings | 12 | EA
      10002002 | Power cable, 0.6/1 kV, 4C × 240 mm² | 5,000 | M
      10003001 | Molded case circuit breaker, 250 A, 3P | 48 | EA
      New | Marine-grade flexible power cable, 4C × 35 mm² | 2,000 | M
      New | Custom motor control center (MCC), per Engineering drawings | 6 | EA
      10002003 | Shielded control cable, 12C × 1.5 mm² | 6,000 | M
      10003002 | Industrial weatherproof distribution enclosure, IP66 | 24 | EA
    MATERIALS

    assert result.valid?, result.errors.to_sentence
    assert_equal 8, result.rows.size
    assert_equal %w[10002001 10002002 10003001 10002003 10003002],
                 result.rows.pluck(:erp_material).compact
    non_catalog_count = result.rows.count { |row| row.fetch(:erp_material).nil? }
    assert_equal 3, non_catalog_count
    assert_equal [12_000, 12, 5_000, 48, 2_000, 6, 6_000, 24],
                 result.rows.pluck(:quantity).map(&:to_i)
    assert_equal "Industrial weatherproof distribution enclosure, IP66", result.rows.last.fetch(:description)
  end

  test "flags unknown and inactive units for review" do
    assert_match(/unknown or inactive/, MaterialImport.parse("Bolts; 10; mystery").errors.first)
    assert_match(/unknown or inactive/, MaterialImport.parse("Bolts; 10; OLD").errors.first)
  end
end
