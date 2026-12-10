require "test_helper"
require "minitest/mock"

class WatchdogChannelTest < ActionCable::Channel::TestCase
  test "streams the commands of the pod that connected" do
    stub_connection(current_user: nil, client: clients(:pod1))

    subscribe

    assert subscription.confirmed?
    assert_equal [WatchdogChannel.watchdog_stream_name(clients(:pod1))], subscription.streams
  end

  test "rejects a user socket" do
    stub_connection(current_user: users(:user1), client: nil)

    subscribe

    assert subscription.rejected?
  end

  test "reports found access points to the pod's page without the pod record" do
    pod = clients(:pod1)
    aps = [{ "ssid" => "Home", "connected" => false, "registered" => true, "signal" => -35 }]
    stub_connection(current_user: nil, client: pod)
    subscribe

    perform :access_points_found, payload: { "aps" => aps }

    assert_equal [{ "event" => "access_points_found", "payload" => { "aps" => aps } }], page_messages(pod)
  end

  test "reports an action error to the pod's page without the pod record" do
    pod = clients(:pod1)
    error = { "action" => "connect", "error" => "timed out", "error_type" => "TimeOutError" }
    stub_connection(current_user: nil, client: pod)
    subscribe

    perform :action_error_report, payload: error

    assert_equal [{ "event" => "action_error_report", "payload" => error }], page_messages(pod)
  end

  test "marks the pod's own Tailscale key as connected" do
    key = tailscale_key(clients(:pod1), "key-pod1")
    stub_connection(current_user: nil, client: clients(:pod1))
    subscribe

    perform :tailscale_connected, payload: { "key_id" => key.key_id }

    assert_not_nil key.reload.consumed_at
  end

  test "refuses to mark another pod's Tailscale key as connected" do
    other_key = tailscale_key(clients(:pod2), "key-pod2")
    stub_connection(current_user: nil, client: clients(:pod1))
    subscribe

    assert_raises(ActiveRecord::RecordNotFound, "another pod's key was accepted") do
      perform :tailscale_connected, payload: { "key_id" => other_key.key_id }
    end
    assert_nil other_key.reload.consumed_at
  end

  test "revokes the pod's own Tailscale key when it disconnects" do
    key = tailscale_key(clients(:pod1), "key-pod1")
    stub_connection(current_user: nil, client: clients(:pod1))
    subscribe

    TailscaleClient.stub(:revoke_key, nil) do
      perform :tailscale_disconnected, payload: { "key_id" => key.key_id }
    end

    assert_not_nil key.reload.revoked_at
  end

  test "refuses to revoke another pod's Tailscale key" do
    other_key = tailscale_key(clients(:pod2), "key-pod2")
    stub_connection(current_user: nil, client: clients(:pod1))
    subscribe

    TailscaleClient.stub(:revoke_key, nil) do
      assert_raises(ActiveRecord::RecordNotFound, "another pod's key was accepted") do
        perform :tailscale_disconnected, payload: { "key_id" => other_key.key_id }
      end
    end
    assert_nil other_key.reload.revoked_at
  end

  private

  def page_messages(pod)
    broadcasts(WatchdogPubChannel.broadcasting_for(pod)).map { |message| ActiveSupport::JSON.decode(message) }
  end

  def tailscale_key(pod, key_id)
    TailscaleClient.stub(:device_auth_key, { "id" => key_id, "expires" => 1.day.from_now, "key" => "tskey-#{key_id}" }) do
      TailscaleAuthKey.create!(client: pod)
    end
  end
end
