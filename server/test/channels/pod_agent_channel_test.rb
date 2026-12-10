require "test_helper"

class PodAgentChannelTest < ActionCable::Channel::TestCase
  test "streams the commands of the pod that connected" do
    stub_connection(current_user: nil, client: clients(:pod1))

    subscribe

    assert subscription.confirmed?
    assert_equal [PodAgentChannel.agent_stream_name(clients(:pod1))], subscription.streams
  end

  test "rejects a user socket" do
    stub_connection(current_user: users(:user1), client: nil)

    subscribe

    assert subscription.rejected?
  end
end
