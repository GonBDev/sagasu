class Project < ApplicationRecord
  BUDGET_CURRENCIES = %w[JPY USD EUR MXN PEN CFP].freeze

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
end
