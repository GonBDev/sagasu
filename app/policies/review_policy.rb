class ReviewPolicy < ApplicationPolicy
  AUTHOR_ROLES = %i[buyer approver].freeze

  class Scope < ApplicationPolicy::Scope
    def resolve
      return scope.none unless user
      return scope.all if user.has_role?(:auditor) || user.has_role?(:keyuser)
      return scope.none unless AUTHOR_ROLES.any? { |role| user.has_role?(role) }

      scope.where(visibility: :organization).or(scope.where(user_id: user.id))
    end
  end

  def index?
    user && (user.has_role?(:auditor) || user.has_role?(:keyuser) || author_role?)
  end

  def create?
    writes_allowed? && author_role?
  end

  def update?
    create? && record.user_id == user.id
  end

  def destroy?
    writes_allowed? && (user.has_role?(:keyuser) || (author_role? && record.user_id == user.id))
  end

  private

  def writes_allowed?
    user && !user.has_role?(:auditor)
  end

  def author_role?
    AUTHOR_ROLES.any? { |role| user.has_role?(role) }
  end
end
