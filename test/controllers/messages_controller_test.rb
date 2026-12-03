require "test_helper"

class MessagesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include Turbo::Broadcastable::TestHelper

  test "only participants can post and the signed-in user is the sender" do
    first, second, outsider = %w[first second outsider].map do |name|
      User.create!(email: "message-#{name}@example.test", password: "test-password")
    end
    chat = Chat.between(first, second)
    endpoint = chat_messages_path(chat)

    sign_in outsider
    assert_no_difference("Message.count") do
      post endpoint, params: { message: { content: "Unauthorized" } }
      assert_response :not_found
    end

    sign_in first
    get root_path
    first_stream = Turbo::StreamsChannel.signed_stream_name([first, :message_notifications])
    assert_select "turbo-cable-stream-source[signed-stream-name=?]", first_stream
    assert_select "#navbar-message-notification"
    assert_select "#navbar-message-notification .sagasu-nav-message-notification__badge", count: 0

    assert_no_turbo_stream_broadcasts [first, :message_notifications] do
      assert_turbo_stream_broadcasts [second, :message_notifications], count: 1 do
        assert_difference("Message.count", 1) do
          post endpoint, params: { message: { content: "<script>alert('hello')</script>", sender_id: second.id } }
          assert_response :see_other
        end
      end
    end
    assert_equal 0, Message.unread_for(first).count
    assert_equal 1, Message.unread_for(second).count
    assert_equal first, chat.messages.sole.sender
    follow_redirect!
    assert_select "script", text: "alert('hello')", count: 0
    assert_includes response.body, "&lt;script&gt;"

    sign_in second
    get root_path
    second_stream = Turbo::StreamsChannel.signed_stream_name([second, :message_notifications])
    assert_select "turbo-cable-stream-source[signed-stream-name=?]", second_stream
    assert_select "#navbar-message-notification" do
      assert_select ".sagasu-nav-message-notification__badge", text: "1"
      assert_select ".visually-hidden", text: "1 unread message"
    end
  end

  test "an unread broadcast failure does not prevent message persistence" do
    first = User.create!(email: "broadcast-sender@example.test", password: "test-password")
    second = User.create!(email: "broadcast-recipient@example.test", password: "test-password")
    chat = Chat.between(first, second)

    original_broadcast = Turbo::StreamsChannel.method(:broadcast_replace_to)
    Turbo::StreamsChannel.define_singleton_method(:broadcast_replace_to) { |*, **| raise "cable unavailable" }
    begin
      assert_difference "Message.count", 1 do
        chat.messages.create!(sender: first, content: "Persist despite cable failure")
      end
    ensure
      Turbo::StreamsChannel.define_singleton_method(:broadcast_replace_to) do |*args, **kwargs|
        original_broadcast.call(*args, **kwargs)
      end
    end

    assert_equal 1, Message.unread_for(second).count
  end

  test "message validation errors appear beside the composer" do
    first = User.create!(email: "message-error-first@example.test", password: "test-password")
    second = User.create!(email: "message-error-second@example.test", password: "test-password")
    chat = Chat.between(first, second)
    sign_in first

    assert_no_difference("Message.count") do
      post chat_messages_path(chat), params: { message: { content: " " } }
    end
    assert_redirected_to chat_path(chat, anchor: "message-composer")
    follow_redirect!
    assert_select ".message-composer__error[role='alert']", text: "Content can't be blank"
  end
end
