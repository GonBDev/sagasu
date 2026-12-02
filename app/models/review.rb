class Review < ApplicationRecord
  RATING_LABELS = {
    1 => "Very poor",
    2 => "Poor",
    3 => "Satisfactory",
    4 => "Good",
    5 => "Excellent"
  }.freeze

  belongs_to :user
  belongs_to :supplier
  belongs_to :project, optional: true
  belongs_to :bidder_list_version, optional: true

  before_update :reset_verification_after_content_change

  enum :visibility, {
    organization: "organization",
    project: "project"
  }, prefix: true, validate: true

  enum :status, {
    unverified: "unverified",
    verified: "verified",
    disputed: "disputed"
  }, validate: true

  validates :comment, presence: true
  validates :rating,
            numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 5 },
            allow_nil: true
  validates :project, presence: true, if: :visibility_project?
  validate :bidder_list_version_matches_project

  def rating_label
    RATING_LABELS[rating]
  end

  private

  def reset_verification_after_content_change
    return unless status_in_database == "verified"
    return unless will_save_change_to_comment? || will_save_change_to_rating?

    self.status = :unverified
  end

  def bidder_list_version_matches_project
    return unless bidder_list_version && bidder_list_version.project_id != project_id

    errors.add(:bidder_list_version, "must belong to the same RFQ")
  end
end
