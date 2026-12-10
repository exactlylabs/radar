require "test_helper"

class NotificationsChannelTest < ActionCable::Channel::TestCase
  test "streams the subscriber's own notifications whatever email it names" do
    stub_connection(current_user: users(:user1), client: nil)

    subscribe user_email: users(:superuser1).email

    assert subscription.confirmed?
    assert_equal [NotificationsChannel.broadcasting_for("notifications_channel_user1@e.com")], subscription.streams
  end

  test "streams the subscriber's own notifications when it names no email" do
    stub_connection(current_user: users(:user1), client: nil)

    subscribe

    assert subscription.confirmed?
    assert_equal [NotificationsChannel.broadcasting_for("notifications_channel_user1@e.com")], subscription.streams
  end

  test "rejects a socket with no user" do
    stub_connection(current_user: nil, client: clients(:pod1))

    subscribe user_email: users(:user1).email

    assert subscription.rejected?
  end
end
