require "test_helper"

class GroupSupplierTest < ActiveSupport::TestCase
  setup do
    user = User.create!(email: "group-supplier-model@example.test", password: "test-password")
    project = user.projects.create!(title: "Comparison lifecycle")
    @group = project.item_groups.create!(title: "Masonry")
  end

  test "manual comparison candidates are deleted when removed" do
    supplier = Supplier.create!(name: "Manual candidate", active: true)
    candidate = @group.group_suppliers.create!(supplier: supplier, source: :search)

    assert_equal :removed, candidate.remove_from_comparison!
    assert_not GroupSupplier.exists?(candidate.id)
  end

  test "AI candidates are retained as declined and preserve feedback" do
    supplier = Supplier.create!(name: "AI candidate", active: true)
    candidate = @group.group_suppliers.create!(supplier: supplier, source: :ai, ai_suggested: true,
                                               selected: true, feedback_reason: "Capacity needs review")

    assert_equal :declined, candidate.remove_from_comparison!
    candidate.reload
    assert_not candidate.selected?
    assert candidate.declined?
    assert_equal "Capacity needs review", candidate.feedback_reason
    assert_not_includes @group.group_suppliers.comparison_candidates, candidate
  end

  test "AI removal records default decline feedback when none exists" do
    supplier = Supplier.create!(name: "AI candidate without feedback", active: true)
    candidate = @group.group_suppliers.create!(supplier: supplier, source: :ai, ai_suggested: true)

    candidate.remove_from_comparison!

    assert_equal GroupSupplier::COMPARISON_DECLINE_FEEDBACK, candidate.reload.feedback_reason
  end
end
