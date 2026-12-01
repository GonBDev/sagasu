require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  setup do
    @owner = User.create!(email: "project-model-owner@example.test", password: "test-password")
    @project = @owner.projects.create!(title: "Deletable draft")
  end

  test "destroy removes procurement work records but preserves master records" do
    supplier = Supplier.create!(name: "Preserved supplier", active: true)
    group = @project.item_groups.create!(title: "Electrical")
    item = @project.items.create!(description: "Cable", quantity: 2, unit_of_measure: "m", item_group: group)
    ai_run = @project.ai_runs.create!(user: @owner, kind: :supplier_suggestion, status: "completed")
    group_supplier = group.group_suppliers.create!(supplier: supplier, ai_run: ai_run, source: :ai)
    version = @project.bidder_list_versions.create!(created_by: @owner, version_number: 1, snapshot: {})

    @project.destroy!

    assert_not Project.exists?(@project.id)
    assert_not Item.exists?(item.id)
    assert_not ItemGroup.exists?(group.id)
    assert_not GroupSupplier.exists?(group_supplier.id)
    assert_not AiRun.exists?(ai_run.id)
    assert_not BidderListVersion.exists?(version.id)
    assert Supplier.exists?(supplier.id)
    assert User.exists?(@owner.id)
  end

  test "destroy is restricted when approval history exists" do
    approver = User.create!(email: "project-approver@example.test", password: "test-password")
    approval = @project.approvals.create!(approver: approver)

    assert_not @project.destroy
    assert_includes @project.errors.full_messages, "Cannot delete record because dependent approvals exist"
    assert Project.exists?(@project.id)
    assert Approval.exists?(approval.id)
  end

  test "destroy is restricted when reviews exist" do
    supplier = Supplier.create!(name: "Reviewed supplier", active: true)
    review = @project.reviews.create!(user: @owner, supplier: supplier, visibility: :project, comment: "Keep history")

    assert_not @project.destroy
    assert_includes @project.errors.full_messages, "Cannot delete record because dependent reviews exist"
    assert Project.exists?(@project.id)
    assert Review.exists?(review.id)
  end

  test "failed destroy rolls back previously destroyed associations" do
    item = @project.items.create!(description: "Cable", quantity: 2, unit_of_measure: "m")
    group = @project.item_groups.create!(title: "Protected during this test")
    callback = -> { throw :abort }
    ItemGroup.set_callback(:destroy, :before, callback)

    assert_not @project.destroy

    assert Project.exists?(@project.id)
    assert Item.exists?(item.id)
    assert ItemGroup.exists?(group.id)
  ensure
    ItemGroup.skip_callback(:destroy, :before, callback) if callback
  end


  test "validates newly assigned currencies while preserving an unchanged legacy currency" do
    list = ReferenceList.create!(code: "CURRENCIES", name: "Currencies")
    list.reference_values.create!(code: "JPY", label: "Japanese Yen", position: 1)
    list.reference_values.create!(code: "XPF", label: "CFP Franc", active: false)

    assert @project.update(budget_currency: "JPY")
    assert_not @project.update(budget_currency: "XPF")
    @project.update_column(:budget_currency, "CAD")
    assert @project.update(scope: "Historical currency remains")
    assert_not @project.update(budget_currency: "GBP")
  end
end
