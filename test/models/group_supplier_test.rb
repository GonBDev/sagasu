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

  test "buyer declines remain visible while legacy feedback remains hidden" do
    visible_supplier = Supplier.create!(name: "Visible decline", active: true)
    visible = @group.group_suppliers.create!(supplier: visible_supplier, source: :ai, ai_suggested: true)
    legacy_supplier = Supplier.create!(name: "Legacy hidden decline", active: true)
    legacy = @group.group_suppliers.create!(supplier: legacy_supplier, source: :ai, ai_suggested: true,
                                            feedback_reason: "Legacy reason")

    2.times { visible.decline_for_comparison! }

    assert visible.reload.visible_declined?
    assert visible.declined?
    assert_equal GroupSupplier::BUYER_DECLINE_FEEDBACK, visible.feedback_reason
    assert_includes @group.group_suppliers.comparison_candidates, visible
    assert_not_includes @group.group_suppliers.comparison_candidates, legacy
  end

  test "selection and reset clear decision feedback without changing origin" do
    supplier = Supplier.create!(name: "AI-recommended manual candidate", active: true)
    candidate = @group.group_suppliers.create!(supplier:, source: :search, ai_suggested: true,
                                               ai_reason: "Relevant capability")

    candidate.decline_for_comparison!
    2.times { candidate.select_for_comparison! }
    assert candidate.reload.selected?
    assert_nil candidate.feedback_reason
    assert candidate.search?
    assert candidate.ai_suggested?
    assert_equal "Relevant capability", candidate.ai_reason

    2.times { candidate.reset_comparison_decision! }
    assert_not candidate.reload.selected?
    assert_nil candidate.feedback_reason
    assert_includes @group.group_suppliers.comparison_candidates, candidate
  end

  test "manual candidates cannot be declined and visible declines become hidden removals" do
    manual_supplier = Supplier.create!(name: "Manual candidate only", active: true)
    manual = @group.group_suppliers.create!(supplier: manual_supplier, source: :search)
    assert_raises(ArgumentError) { manual.decline_for_comparison! }
    assert_not manual.reload.selected?
    assert_nil manual.feedback_reason

    ai_supplier = Supplier.create!(name: "Declined then removed", active: true)
    ai_candidate = @group.group_suppliers.create!(supplier: ai_supplier, source: :ai, ai_suggested: true)
    ai_candidate.decline_for_comparison!
    ai_candidate.remove_from_comparison!

    assert_equal GroupSupplier::COMPARISON_DECLINE_FEEDBACK, ai_candidate.reload.feedback_reason
    assert_not ai_candidate.visible_declined?
    assert_not_includes @group.group_suppliers.comparison_candidates, ai_candidate
  end
end
