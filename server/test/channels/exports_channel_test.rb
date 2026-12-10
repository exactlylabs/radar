require "test_helper"

class ExportsChannelTest < ActionCable::Channel::TestCase
  test "streams only the subscriber's own exports" do
    stub_connection(current_user: users(:user1), client: nil)

    subscribe

    assert subscription.confirmed?
    assert_equal [ExportsChannel.broadcasting_for(users(:user1))], subscription.streams
  end

  test "rejects a socket with no user" do
    stub_connection(current_user: nil, client: clients(:pod1))

    subscribe

    assert subscription.rejected?
  end
end
