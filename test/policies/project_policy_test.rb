require "test_helper"

class ProjectPolicyTest < ActiveSupport::TestCase
  setup do
    @owner = User.create!(email: "policy-owner@example.test", password: "test-password")
    @owner.user_roles.create!(role: :buyer)
    @other_buyer = User.create!(email: "policy-other-buyer@example.test", password: "test-password")
    @other_buyer.user_roles.create!(role: :buyer)
    @admin = User.create!(email: "policy-admin@example.test", password: "test-password")
    @admin.user_roles.create!(role: :admin)
    @project = @owner.projects.create!(title: "Policy project")
  end

  test "destroy permits the owning buyer only while the project is editable" do
    assert ProjectPolicy.new(@owner, @project).destroy?
    assert_not ProjectPolicy.new(@other_buyer, @project).destroy?

    @project.pending_approval!

    assert_not ProjectPolicy.new(@owner, @project).destroy?
  end

  test "destroy permits admin across ownership but preserves the status boundary" do
    assert ProjectPolicy.new(@admin, @project).destroy?

    @project.approved!

    assert_not ProjectPolicy.new(@admin, @project).destroy?
  end

  test "admin can manage another owner's project only while it is editable" do
    policy = ProjectPolicy.new(@admin, @project)

    assert policy.update?
    assert policy.add_material?
    assert policy.edit_material?
    assert policy.manage_item_groups?
    assert policy.submit_approval?

    @project.pending_approval!

    assert_not policy.update?
    assert_not policy.add_material?
    assert_not policy.edit_material?
    assert_not policy.manage_item_groups?
    assert_not policy.submit_approval?
  end

  test "admin has organization-wide read access and can prepare approved invitations" do
    policy = ProjectPolicy.new(@admin, @project)

    assert policy.show?
    assert policy.read_approval_comments?
    assert_not policy.prepare_supplier_invitations?

    @project.approved!

    assert policy.prepare_supplier_invitations?
  end

  test "assigned reviewer workflow is not replaced by the admin role" do
    @project.pending_approval!

    assert_not ProjectPolicy.new(@admin, @project).comment_on_approval?
  end

  test "admin can create projects without an additional buyer role" do
    assert ProjectPolicy.new(@admin, Project.new).create?
  end
end
