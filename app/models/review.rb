class Review < ApplicationRecord
  belongs_to :user
  belongs_to :supplier
  belongs_to :project, optional: true
  belongs_to :bidder_list_version, optional: true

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
  validates :project, presence: true, if: :visibility_project?
  validate :bidder_list_version_matches_project

  private

  def bidder_list_version_matches_project
    return unless bidder_list_version && bidder_list_version.project_id != project_id

    errors.add(:bidder_list_version, "must belong to the same RFQ")
  end
end
