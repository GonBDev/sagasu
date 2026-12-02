class SupplierPolicy < ApplicationPolicy
  HISTORICAL_DATA_ROLES = %i[buyer approver viewer keyuser auditor admin].freeze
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
  end

  def index?
    user.present?
  end

  def show?
    index?
  end

  def view_purchase_history? = historical_data_reader?
  def view_purchase_prices? = historical_data_reader?
  def view_homologations? = historical_data_reader?

  private

  def historical_data_reader?
    user.present? && HISTORICAL_DATA_ROLES.any? { |role| user.has_role?(role) }
  end
end
