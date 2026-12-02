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
