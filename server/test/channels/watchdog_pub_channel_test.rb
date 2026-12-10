require "test_helper"

class WatchdogPubChannelTest < ActionCable::Channel::TestCase
  test "lets a member of the pod's account order a WiFi scan" do
    pod = clients(:pod1)
    UsersAccount.create!(user: users(:user1), account: accounts(:root), joined_at: Time.current)
    stub_connection(current_user: users(:user1), client: nil)

    subscribe id: pod.id
    perform :scan_wifi

    assert_equal [WatchdogPubChannel.broadcasting_for(pod)], subscription.streams
    assert_broadcast_on WatchdogChannel.watchdog_stream_name(pod), { event: "scan_wireless_networks", payload: {} }
  end

  test "lets a user of an account the pod's account is shared with subscribe" do
    pod = clients(:pod1)
    UsersAccount.create!(user: users(:user1), account: accounts(:exportaccount), joined_at: Time.current)
    SharedAccount.create!(original_account_id: accounts(:root).id, shared_to_account_id: accounts(:exportaccount).id, shared_at: Time.current)
    stub_connection(current_user: users(:user1), client: nil)

    subscribe id: pod.id

    assert_equal [WatchdogPubChannel.broadcasting_for(pod)], subscription.streams
  end

  test "lets a super user subscribe to any pod" do
    pod = clients(:no_account)
    stub_connection(current_user: users(:superuser1), client: nil)

    subscribe id: pod.id

    assert_equal [WatchdogPubChannel.broadcasting_for(pod)], subscription.streams
  end

  test "rejects a subscriber outside the pod's account" do
    UsersAccount.create!(user: users(:user1), account: accounts(:exportaccount), joined_at: Time.current)
    stub_connection(current_user: users(:user1), client: nil)

    subscribe id: clients(:pod1).id

    assert subscription.rejected?
    assert_no_streams
  end

  test "rejects a socket with no user" do
    stub_connection(current_user: nil, client: clients(:pod2))

    subscribe id: clients(:pod1).id

    assert subscription.rejected?
  end
end
