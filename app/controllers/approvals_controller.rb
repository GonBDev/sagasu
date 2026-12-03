class ApprovalsController < ApplicationController
  after_action :verify_authorized

  rescue_from Pundit::NotAuthorizedError do
    head :forbidden
  end

  def index
    authorize Approval
    @show_approvers = current_user.has_role?(:admin)
    approvals = Approval.where.not(bidder_list_version_id: nil)
    approvals = approvals.where(approver: current_user) unless @show_approvers
    @approval_counts = approvals.group(:status).count
    @approvals = approvals.pending.joins(:project)
                          .where(projects: { status: :pending_approval })
                          .includes(:approver, :bidder_list_version, project: :user)
                          .order(:created_at, :id)
    @recent_approvals = approvals.where(status: %i[approved returned])
                                 .includes(:approver, :bidder_list_version, project: :user)
                                 .order(decided_at: :desc, id: :desc).limit(5)
  end

  def decide
    approval = Approval.find(params[:id])
    authorize approval

    decision = params[:decision]
    comment = params[:comment].to_s.strip
    unless %w[approved returned].include?(decision)
      return redirect_to bidder_list_approval_project_path(approval.project_id),
                         alert: "Choose a valid approval decision.", status: :see_other
    end
    if decision == "returned" && comment.blank?
      return redirect_to bidder_list_approval_project_path(approval.project_id),
                         alert: "Enter a comment when returning the bidder list.", status: :see_other
    end

    project = approval.project
    project.with_lock do
      approval.lock!
      authorize approval
      approval.update!(status: decision, comment: comment, decided_at: Time.current)
      project.update!(status: decision)
      create_decision_message!(approval, comment)
    end
    broadcast_approval_refresh(project)

    notice = approval.approved? ? "Bidder list approved." : "Bidder list returned to the buyer."
    redirect_to bidder_list_approval_project_path(project), notice: notice, status: :see_other
  end

  private

  def create_decision_message!(approval, comment)
    project = approval.project
    bidder_list_version = approval.bidder_list_version
    snapshot_project = bidder_list_version.snapshot.fetch("project")
    engineering_requisition = snapshot_project["erp_rfq"]
    reference = engineering_requisition.present? ? " (Engineering requisition: #{engineering_requisition})" : ""
    result = approval.approved? ? "Approved" : "Returned"
    content = "#{result} bidder list version #{bidder_list_version.version_number} " \
              "for #{snapshot_project.fetch('title')}#{reference}."
    content += "\nComment: #{comment}" if comment.present?

    Chat.between(approval.approver, project.user).messages.create!(sender: approval.approver, content: content)
  end

  def broadcast_approval_refresh(project)
    Turbo::StreamsChannel.broadcast_refresh_to(project, :approval_workspace, project.user)
  rescue StandardError => e
    Rails.logger.warn("Approval-workspace broadcast failed project_id=#{project.id} error=#{e.class}")
  end
end
