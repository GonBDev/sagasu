class ReferenceListPolicy < ApplicationPolicy
  def index?
    enablement_manager?
  end

  def show?
    enablement_manager? && record.code.in?(ReferenceList::DEFINED_CODES)
  end

  class Scope < ApplicationPolicy::Scope
    def resolve
      return scope.none unless user&.has_role?(:admin) || user&.has_role?(:keyuser)

      scope.where(code: ReferenceList::DEFINED_CODES)
    end
  end

  private

  def enablement_manager?
    user && (user.has_role?(:admin) || user.has_role?(:keyuser))
  end
end
