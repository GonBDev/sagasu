class Project < ApplicationRecord
  belongs_to :user

  has_many :approvals, dependent: :restrict_with_error
  has_many :reviews, dependent: :restrict_with_error

  has_many :items, dependent: :destroy
  has_many :item_groups, dependent: :destroy
  has_many :ai_runs, dependent: :destroy
  has_many :bidder_list_versions, dependent: :destroy

  enum :status, {
    draft: "draft",
    pending_approval: "pending_approval",
    approved: "approved",
    returned: "returned"
  }, validate: true

  validates :title, presence: true
  validate :budget_currency_is_active, if: :validate_budget_currency?

  def self.active_budget_currencies
    ReferenceList.values_for(ReferenceList::CURRENCIES)
  rescue ActiveRecord::RecordNotFound
    ReferenceValue.none
  end

  private

  def validate_budget_currency?
    budget_currency.present? && (new_record? || will_save_change_to_budget_currency?)
  end

  def budget_currency_is_active
    return unless ReferenceList.exists?(code: ReferenceList::CURRENCIES)
    return if self.class.active_budget_currencies.exists?(code: budget_currency)

    errors.add(:budget_currency, "must be an active configured currency")
  end
end
