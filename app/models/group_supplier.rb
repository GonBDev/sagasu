class GroupSupplier < ApplicationRecord
  COMPARISON_DECLINE_FEEDBACK = "Declined from supplier comparison".freeze
  BUYER_DECLINE_FEEDBACK = "Declined by buyer".freeze

  belongs_to :item_group
  belongs_to :supplier
  belongs_to :ai_run, optional: true

  enum :source, { ai: "ai", search: "search" }, validate: true

  validates :supplier_id, uniqueness: { scope: :item_group_id }
  validate :ai_run_belongs_to_same_project

  scope :comparison_candidates, lambda {
    declined_ids = where(ai_suggested: true, selected: false)
                   .where.not(feedback_reason: [nil, ""])
                   .where.not(feedback_reason: BUYER_DECLINE_FEEDBACK)
                   .select(:id)
    where.not(id: declined_ids)
  }

  def declined?
    ai_suggested? && !selected? && feedback_reason.present?
  end

  def visible_declined?
    ai_suggested? && !selected? && feedback_reason == BUYER_DECLINE_FEEDBACK
  end

  def select_for_comparison!
    update!(selected: true, feedback_reason: nil)
  end

  def decline_for_comparison!
    raise ArgumentError, "Only AI-suggested suppliers can be declined." unless ai_suggested?

    update!(selected: false, feedback_reason: BUYER_DECLINE_FEEDBACK)
  end

  def reset_comparison_decision!
    update!(selected: false, feedback_reason: nil)
  end

  def remove_from_comparison!
    if ai_suggested?
      update!(selected: false, feedback_reason: hidden_removal_feedback)
      :declined
    else
      destroy!
      :removed
    end
  end

  private

  def hidden_removal_feedback
    return COMPARISON_DECLINE_FEEDBACK if feedback_reason == BUYER_DECLINE_FEEDBACK

    feedback_reason.presence || COMPARISON_DECLINE_FEEDBACK
  end

  def ai_run_belongs_to_same_project
    return if ai_run.nil? || item_group.nil?
    return if ai_run.project == item_group.project

    errors.add(:ai_run, "must belong to the same project as the item group")
  end
end
