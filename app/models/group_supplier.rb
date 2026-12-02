class GroupSupplier < ApplicationRecord
  COMPARISON_DECLINE_FEEDBACK = "Declined from supplier comparison".freeze

  belongs_to :item_group
  belongs_to :supplier
  belongs_to :ai_run, optional: true

  enum :source, { ai: "ai", search: "search" }, validate: true

  validates :supplier_id, uniqueness: { scope: :item_group_id }
  validate :ai_run_belongs_to_same_project

  scope :comparison_candidates, lambda {
    declined_ids = where(ai_suggested: true, selected: false)
                   .where.not(feedback_reason: [nil, ""])
                   .select(:id)
    where.not(id: declined_ids)
  }

  def declined?
    ai_suggested? && !selected? && feedback_reason.present?
  end

  def remove_from_comparison!
    if ai_suggested?
      update!(selected: false, feedback_reason: feedback_reason.presence || COMPARISON_DECLINE_FEEDBACK)
      :declined
    else
      destroy!
      :removed
    end
  end

  private

  def ai_run_belongs_to_same_project
    return if ai_run.nil? || item_group.nil?
    return if ai_run.project == item_group.project

    errors.add(:ai_run, "must belong to the same project as the item group")
  end
end
