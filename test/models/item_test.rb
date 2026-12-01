require "test_helper"

class ItemTest < ActiveSupport::TestCase
  setup do
    owner = User.create!(email: "item-reference-owner@example.test", password: "test-password")
    @project = owner.projects.create!(title: "Units")
    list = ReferenceList.create!(code: "UNITS_OF_MEASURE", name: "Units")
    list.reference_values.create!(code: "EA", label: "Each", metadata: { aliases: %w[each pcs] })
    list.reference_values.create!(code: "OLD", label: "Old", active: false)
  end

  test "normalizes new aliases and rejects unknown or inactive units" do
    item = @project.items.create!(description: "Bolts", quantity: 2, unit_of_measure: "pcs")
    assert_equal "EA", item.unit_of_measure
    assert_not @project.items.new(description: "Unknown", quantity: 1, unit_of_measure: "box").valid?
    assert_not @project.items.new(description: "Inactive", quantity: 1, unit_of_measure: "OLD").valid?
  end

  test "allows an unchanged historical unit but validates a changed unit" do
    item = @project.items.create!(description: "Legacy", quantity: 1, unit_of_measure: "EA")
    item.update_column(:unit_of_measure, "legacy unit")
    assert item.update(description: "Edited description")
    assert_not item.update(unit_of_measure: "another legacy unit")
  end

  test "unit normalization never rewrites saved bidder list snapshots" do
    item = @project.items.create!(description: "Bolts", quantity: 1, unit_of_measure: "EA")
    snapshot = { "materials" => [{ "id" => item.id, "unit_of_measure" => "legacy-unit" }] }
    version = @project.bidder_list_versions.create!(created_by: @project.user, version_number: 1, snapshot: snapshot)

    item.update!(unit_of_measure: "pcs")

    assert_equal "EA", item.reload.unit_of_measure
    assert_equal snapshot, version.reload.snapshot
  end
end
