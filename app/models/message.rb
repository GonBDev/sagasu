class Message < ApplicationRecord
  MAX_LENGTH = 5_000

  belongs_to :chat, touch: true
  belongs_to :sender, class_name: "User"
  belongs_to :task, optional: true

  validates :content, presence: true, length: { maximum: MAX_LENGTH }
  validate :sender_is_participant
  validate :task_is_assigned_to_recipient

  after_create_commit :broadcast_recipient_unread_count

  def self.unread_for(user)
    where(chat_id: Chat.for_user(user).select(:id), read_at: nil).where.not(sender: user)
  end

  def self.broadcast_unread_count_to(user)
    Turbo::StreamsChannel.broadcast_replace_to(
      user, :message_notifications,
      target: "navbar-message-notification",
      partial: "shared/navbar_message_notification",
      locals: { unread_count: unread_for(user).count }
    )
  rescue StandardError => e
    Rails.logger.warn("Unread-message broadcast failed user_id=#{user.id} error=#{e.class}")
  end

  private

  def broadcast_recipient_unread_count
    return if chat.notes?

    self.class.broadcast_unread_count_to(chat.other_participant(sender))
  end

  def task_is_assigned_to_recipient
    return unless task && chat && sender
    return if !chat.notes? && chat.other_participant(sender).id == task.assignee_id

    errors.add(:task, "must be assigned to the message recipient")
  end

  def sender_is_participant
    return unless chat && sender
    return if chat.includes_user?(sender)

    errors.add(:sender, "must be a conversation participant")
  end
end
