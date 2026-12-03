require "test_helper"

class ApprovalsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test "approver sees scoped summary pending work and recent decisions" do
    buyer = account("approval-buyer", :buyer)
    approver = account("approval-reviewer", :approver)
    pending_project = buyer.projects.create!(title: "Pending selection", status: :pending_approval)
    returned_project = buyer.projects.create!(title: "Returned selection", status: :returned)
    pending_version = version_for(pending_project, buyer)
    returned_version = version_for(returned_project, buyer)
    pending_project.approvals.create!(approver: approver, bidder_list_version: pending_version)
    returned_project.approvals.create!(approver: approver, bidder_list_version: returned_version,
                                       status: :returned, decided_at: 1.day.ago)
    sign_in approver

    get approvals_path

    assert_response :success
    assert_select ".approvals-summary article", count: 3
    assert_select ".approval-card h2", text: "Pending selection"
    assert_select "#recent-decisions-title"
    assert_select ".approvals-recent h2", text: "Returned selection"
  end

  test "approver can approve without a decision comment" do
    buyer = account("optional-comment-buyer", :buyer)
    approver = account("optional-comment-reviewer", :approver)
    project = buyer.projects.create!(title: "Approve without comment", status: :pending_approval)
    approval = project.approvals.create!(approver: approver, bidder_list_version: version_for(project, buyer))
    sign_in approver

    get bidder_list_approval_project_path(project)
    assert_response :success
    assert_select "label[for='comment']", text: "Decision comment (required only when returning)"
    assert_select "textarea[name='comment'][required]", count: 0

    patch decide_approval_path(approval), params: { decision: "approved", comment: "" }

    assert_redirected_to bidder_list_approval_project_path(project)
    assert_equal "Bidder list approved.", flash[:notice]
    assert approval.reload.approved?
    assert project.reload.approved?
    assert_predicate approval.comment, :blank?
  end

  test "returning a bidder list still requires a decision comment" do
    buyer = account("return-comment-buyer", :buyer)
    approver = account("return-comment-reviewer", :approver)
    project = buyer.projects.create!(title: "Return with comment", status: :pending_approval)
    approval = project.approvals.create!(approver: approver, bidder_list_version: version_for(project, buyer))
    sign_in approver

    patch decide_approval_path(approval), params: { decision: "returned", comment: " " }

    assert_redirected_to bidder_list_approval_project_path(project)
    assert_equal "Enter a comment when returning the bidder list.", flash[:alert]
    assert approval.reload.pending?
    assert project.reload.pending_approval?

    patch decide_approval_path(approval), params: { decision: "returned", comment: "Please revise the shortlist." }
    assert_equal "Bidder list returned to the buyer.", flash[:notice]
    assert approval.reload.returned?
    assert_equal "Please revise the shortlist.", approval.comment
    assert project.reload.returned?
  end

  private

  def account(name, role)
    User.create!(email: "#{name}@example.test", password: "test-password").tap do |user|
      user.user_roles.create!(role: role)
    end
  end

  def version_for(project, creator)
    project.bidder_list_versions.create!(created_by: creator, version_number: 1,
                                         snapshot: BidderListSnapshot.for_project(project))
  end
end
