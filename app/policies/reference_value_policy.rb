class ReferenceValuePolicy < ApplicationPolicy
  def create?
    enablement_manager? && record.reference_list&.code.in?(ReferenceList::DEFINED_CODES)
  end

  def update?
    create?
  end

  def reorder?
    update?
  end

  private

  def enablement_manager?
    user && (user.has_role?(:admin) || user.has_role?(:keyuser))
  end
end
