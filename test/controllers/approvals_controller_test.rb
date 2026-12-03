require "test_helper"

class ApprovalsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include Turbo::Broadcastable::TestHelper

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
    project = buyer.projects.create!(title: "Approve without comment", erp_rfq: "P201-E001",
                                     status: :pending_approval)
    approval = project.approvals.create!(approver: approver, bidder_list_version: version_for(project, buyer))
    sign_in approver

    get bidder_list_approval_project_path(project)
    assert_response :success
    assert_select "label[for='comment']", text: "Decision comment (required only when returning)"
    assert_select "textarea[name='comment'][required]", count: 0

    assert_turbo_stream_broadcasts [buyer, :message_notifications], count: 1 do
      assert_turbo_stream_broadcasts [project, :approval_workspace, buyer], count: 1 do
        unrelated = buyer.projects.create!(title: "Unrelated approval stream")
        assert_no_turbo_stream_broadcasts [unrelated, :approval_workspace, buyer] do
          assert_difference "Message.count", 1 do
            patch decide_approval_path(approval), params: { decision: "approved", comment: "" }
          end
        end
      end
    end

    assert_redirected_to bidder_list_approval_project_path(project)
    assert_equal "Bidder list approved.", flash[:notice]
    assert approval.reload.approved?
    assert project.reload.approved?
    assert_predicate approval.comment, :blank?
    notification = Chat.between(buyer, approver).messages.order(:id).last
    assert_equal approver, notification.sender
    assert_nil notification.read_at
    assert_includes notification.content, "Approved bidder list version 1"
    assert_includes notification.content, project.title
    assert_includes notification.content, "Engineering requisition: P201-E001"

    assert_no_difference "Message.count" do
      patch decide_approval_path(approval), params: { decision: "approved", comment: "Repeated" }
    end
    assert_response :forbidden
  end

  test "returning a bidder list still requires a decision comment" do
    buyer = account("return-comment-buyer", :buyer)
    approver = account("return-comment-reviewer", :approver)
    project = buyer.projects.create!(title: "Return with comment", status: :pending_approval)
    approval = project.approvals.create!(approver: approver, bidder_list_version: version_for(project, buyer))
    outsider = account("return-comment-outsider", :approver)

    sign_in outsider
    assert_no_difference "Message.count" do
      patch decide_approval_path(approval), params: { decision: "returned", comment: "Unauthorized" }
    end
    assert_response :forbidden

    sign_in approver

    assert_no_turbo_stream_broadcasts [project, :approval_workspace, buyer] do
      assert_no_difference "Message.count" do
        patch decide_approval_path(approval), params: { decision: "returned", comment: " " }
      end
    end

    assert_redirected_to bidder_list_approval_project_path(project)
    assert_equal "Enter a comment when returning the bidder list.", flash[:alert]
    assert approval.reload.pending?
    assert project.reload.pending_approval?

    assert_turbo_stream_broadcasts [buyer, :message_notifications], count: 1 do
      assert_turbo_stream_broadcasts [project, :approval_workspace, buyer], count: 1 do
        assert_difference "Message.count", 1 do
          patch decide_approval_path(approval),
                params: { decision: "returned", comment: "Please revise the shortlist." }
        end
      end
    end
    assert_equal "Bidder list returned to the buyer.", flash[:notice]
    assert approval.reload.returned?
    assert_equal "Please revise the shortlist.", approval.comment
    assert project.reload.returned?
    notification = Chat.between(buyer, approver).messages.order(:id).last
    assert_includes notification.content, "Returned bidder list version 1"
    assert_includes notification.content, "Comment: Please revise the shortlist."

    sign_in buyer
    get bidder_list_approval_project_path(project)
    assert_select "[data-controller='disclosure'][data-disclosure-state-value='returned']"
    assert_select "button[data-disclosure-key='review-and-comments'][aria-expanded='true']"
    assert_select "aside", text: /Please revise the shortlist\./
  end

  test "a failed decision message rolls back the decision and broadcasts nothing" do
    buyer = account("failed-message-buyer", :buyer)
    approver = account("failed-message-reviewer", :approver)
    project = buyer.projects.create!(title: "X" * Message::MAX_LENGTH, status: :pending_approval)
    approval = project.approvals.create!(approver: approver, bidder_list_version: version_for(project, buyer))
    sign_in approver

    assert_no_turbo_stream_broadcasts [buyer, :message_notifications] do
      assert_no_turbo_stream_broadcasts [project, :approval_workspace, buyer] do
        assert_no_difference "Message.count" do
          patch decide_approval_path(approval), params: { decision: "approved", comment: "" }
          assert_response :unprocessable_content
        end
      end
    end

    assert approval.reload.pending?
    assert project.reload.pending_approval?
  end

  test "a workspace broadcast failure does not undo a committed approval" do
    buyer = account("broadcast-failure-buyer", :buyer)
    approver = account("broadcast-failure-reviewer", :approver)
    project = buyer.projects.create!(title: "Broadcast failure", status: :pending_approval)
    approval = project.approvals.create!(approver: approver, bidder_list_version: version_for(project, buyer))
    sign_in approver

    original_broadcast = Turbo::StreamsChannel.method(:broadcast_refresh_to)
    Turbo::StreamsChannel.define_singleton_method(:broadcast_refresh_to) { |*, **| raise "cable unavailable" }
    begin
      assert_difference "Message.count", 1 do
        patch decide_approval_path(approval), params: { decision: "approved", comment: "" }
      end
    ensure
      Turbo::StreamsChannel.define_singleton_method(:broadcast_refresh_to) do |*args, **kwargs|
        original_broadcast.call(*args, **kwargs)
      end
    end

    assert_redirected_to bidder_list_approval_project_path(project)
    assert approval.reload.approved?
    assert project.reload.approved?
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
