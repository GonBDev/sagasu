class ProjectPolicy < ApplicationPolicy
  # NOTE: Up to Pundit v2.3.1, the inheritance was declared as
  # `Scope < Scope` rather than `Scope < ApplicationPolicy::Scope`.
  # In most cases the behavior will be identical, but if updating existing
  # code, beware of possible changes to the ancestors:
  # https://gist.github.com/Burgestrand/4b4bc22f31c8a95c425fc0e30d7ef1f5

  class Scope < ApplicationPolicy::Scope
    # NOTE: Be explicit about which records you allow access to!
    # def resolve
    #   scope.all
    # end
    def resolve
      return scope.all if user.has_role?(:admin) ||
                          user.has_role?(:viewer) ||
                          user.has_role?(:auditor) # Let viewers, admin and auditors list all RFQs.

      scope.where(user_id: user.id) # Limit everyone else to their own RFQs.
    end
  end

  def create?
    user.has_role?(:admin) || user.has_role?(:buyer)
  end

  def show?
    record.user_id == user.id ||
      user.has_role?(:admin) ||
      user.has_role?(:viewer) ||
      user.has_role?(:auditor)
    # Allow owners, viewers, and auditors to open RFQs.
  end

  def update?
    editable_project?
  end

  def destroy?
    editable_project?
  end

  def add_material?
    editable_project?
  end

  def edit_material?
    editable_project?
  end

  def manage_item_groups?
    editable_project?
  end

  def approval_workspace?
    show? || user.has_role?(:admin) ||
      (user.has_role?(:approver) && record.approvals.where(approver: user).exists?)
  end

  def prepare_supplier_invitations?
    record.approved? && (user.has_role?(:admin) || owning_buyer?)
  end

  def submit_approval?
    editable_project?
  end

  def read_approval_comments?
    user.has_role?(:admin) || owning_buyer? || user.has_role?(:auditor) || assigned_to_latest_approval?
  end

  def comment_on_approval?
    return true if manage_item_groups?
    return false unless record.pending_approval? && user.has_role?(:approver)

    approval = latest_approval
    approval.present? && ApprovalPolicy.new(user, approval).decide?
  end

  def remove_approval_supplier?
    manage_item_groups?
  end

  private

  def owning_buyer?
    user.has_role?(:buyer) && record.user_id == user.id
  end

  def assigned_to_latest_approval?
    user.has_role?(:approver) && latest_approval&.approver_id == user.id
  end

  def latest_approval
    record.approvals.order(created_at: :desc, id: :desc).first
  end

  def editable_project?
    return false unless record.draft? || record.returned?

    user.has_role?(:admin) || owning_buyer?
  end
end
