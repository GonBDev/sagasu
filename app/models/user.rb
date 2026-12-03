class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  has_many :user_roles, dependent: :destroy # Give each account multiple grants and remove them when the account is deleted.
  has_many :projects
  has_many :chats_as_participant_one, class_name: "Chat", foreign_key: :participant_one_id, dependent: :destroy
  has_many :chats_as_participant_two, class_name: "Chat", foreign_key: :participant_two_id, dependent: :destroy
  has_many :approvals, foreign_key: :approver_id, inverse_of: :approver
  has_many :reviews
  belongs_to :reports_to, class_name: "User", optional: true, inverse_of: :direct_reports
  has_many :direct_reports, class_name: "User", foreign_key: :reports_to_id,
                            inverse_of: :reports_to, dependent: :nullify
  has_one_attached :avatar

  AVATAR_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze
  AVATAR_MAX_SIZE = 5.megabytes

  validate :validate_avatar, if: -> { avatar.attached? && attachment_changes.key?("avatar") }
  validate :reports_to_hierarchy_is_acyclic, if: :will_save_change_to_reports_to_id?
  validates :reports_to, presence: true, if: -> { reports_to_id.present? }

  before_destroy :protect_last_admin, prepend: true # Check before dependent role grants are deleted.

  def has_role?(role) # Check for a specific grant on this account.
    user_roles.exists?(role: role) # Read the grant from the role assignments table.
  end # End the role check.

  private # Keep the account-deletion callback internal.

  def validate_avatar
    upload = attachment_changes.fetch("avatar").attachable
    content_type = if upload.is_a?(ActionDispatch::Http::UploadedFile)
      Marcel::MimeType.for(upload.open)
    else
      avatar.blob.content_type
    end

    unless AVATAR_CONTENT_TYPES.include?(content_type)
      errors.add(:avatar, "must be a JPEG, PNG, or WebP image")
    end

    if avatar.blob.byte_size > AVATAR_MAX_SIZE
      errors.add(:avatar, "must be 5 MB or smaller")
    end
  end

  def protect_last_admin # Check the remaining admin grants during account deletion.
    UserRole.connection.execute("LOCK TABLE user_roles IN SHARE ROW EXCLUSIVE MODE") # Use the same lock as role revocation.
    # Allow deletion when this account is not the sole admin.
    return unless has_role?(:admin) && UserRole.admin.count == 1

    errors.add(:base, "The last admin account cannot be deleted.") # Explain why the account must remain.
    throw :abort # Stop deletion before dependent records are removed.
  end # Finish the last-admin check.

  def reports_to_hierarchy_is_acyclic
    manager = reports_to
    visited_ids = []

    while manager
      if manager == self || (persisted? && manager.id == id) || visited_ids.include?(manager.id)
        errors.add(:reports_to, "must not create a reporting cycle")
        return
      end

      visited_ids << manager.id
      manager = manager.reports_to
    end
  end
end
