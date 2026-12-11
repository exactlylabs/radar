require "test_helper"

class ClientTest < ActiveSupport::TestCase
  test "when client and location are from different account expect failure" do
    location = locations(:different_account)
    client = clients(:pod1)
    client.location = location
    assert !client.save
  end

  test "when client and location are from same account expect success" do
    location = locations(:online1)
    client = clients(:pod1)
    client.location = location
    assert client.save
  end

  test "when client location changed, and offline, expect ip and autonomous_system to be cleared" do
    client = clients(:offline_with_autonomous_system_and_location)
    client.update!(location: nil)
    client.reload
    assert_nil client.ip
    assert_nil client.autonomous_system
  end

  test "when client location changed, and online, expect ip and autonomous_system to not be cleared" do
    client = clients(:online_with_autonomous_system_and_location)
    client.update!(location: nil)
    client.reload
    assert_not_nil client.ip
    assert_not_nil client.autonomous_system
  end

  test "two pods created after the same srand seed get different unix users" do
    srand(1234)
    first = Client.create!.unix_user
    srand(1234)
    second = Client.create!.unix_user

    assert_not_equal first, second
  end

  test "a unix user is r and 11 characters from a to z and 2 to 9 without o and l" do
    unix_users = Array.new(100) { Client.create!.unix_user }

    assert unix_users.all? { |unix_user| unix_user.match?(/\Ar[a-km-np-z2-9]{11}\z/) }
    assert_equal "abcdefghijkmnpqrstuvwxyz23456789".chars.sort, unix_users.map { |unix_user| unix_user[1..] }.join.chars.uniq.sort
  end

  test "a pod whose secret was hashed at the minimum cost authenticates with that secret only" do
    pod = clients(:pod1)
    pod.update_columns(secret_digest: BCrypt::Password.create("aB3dE5fG7hJ", cost: BCrypt::Engine::MIN_COST))

    assert_equal pod, pod.authenticate_secret("aB3dE5fG7hJ")
    assert_nil pod.authenticate_secret("aB3dE5fG7hK")
  end
end

class ClientLatestMeasurementPreloadTest < ActiveSupport::TestCase
  test "preload_latest_measurements matches latest_measurement, with and without an account" do
    with_account = clients(:online_with_autonomous_system_and_location)
    without = clients(:no_account)
    without.update_columns(account_id: nil)
    now = Time.current
    # Older complete, newest complete, a newer one with no download (ignored) and one under
    # another account (ignored): the latest is the newest complete one of the client's account.
    Measurement.create!(client: with_account, account_id: with_account.account_id, download: 1, upload: 1, created_at: now - 3.hours, updated_at: now)
    expected = Measurement.create!(client: with_account, account_id: with_account.account_id, download: 2, upload: 2, created_at: now - 2.hours, updated_at: now)
    Measurement.create!(client: with_account, account_id: with_account.account_id, download: nil, upload: 3, created_at: now - 1.hour, updated_at: now)
    Measurement.create!(client: with_account, account_id: accounts(:superaccount).id, download: 4, upload: 4, created_at: now, updated_at: now)
    expected_none = Measurement.create!(client: without, account_id: nil, download: 5, upload: 5, created_at: now - 1.hour, updated_at: now)

    loaded = Client.preload_latest_measurements(Client.where(id: [with_account.id, without.id]).order(:id))
    by_id = loaded.index_by(&:id)
    assert_equal expected, by_id[with_account.id].latest_measurement
    assert_equal expected_none, by_id[without.id].latest_measurement
    # The same answers as the per-client query.
    assert_equal expected, Client.find(with_account.id).latest_measurement
    assert_equal expected_none, Client.find(without.id).latest_measurement
    # A preloaded client answers without a query; a fresh one still queries.
    queries = 0
    ActiveSupport::Notifications.subscribed(->(*) { queries += 1 }, "sql.active_record") { by_id[with_account.id].latest_measurement }
    assert_equal 0, queries
    assert_equal [], Client.preload_latest_measurements(Client.none)
  end
end

class ClientSyncNetworkInterfacesTest < ActiveSupport::TestCase
  test "sync_network_interfaces writes only the interfaces that changed" do
    client = clients(:online_with_autonomous_system_and_location)
    reported = [
      { "name" => "eth0", "mac" => "aa:bb", "ips" => ["10.0.0.2"], "is_wlan" => false, "default" => true },
      { "name" => "wlan0", "mac" => "cc:dd", "ips" => ["10.0.0.3"], "is_wlan" => true, "default" => false },
    ]
    client.sync_network_interfaces(reported)
    assert_equal %w[eth0 wlan0], client.pod_network_interfaces.order(:name).pluck(:name)
    assert_equal true, client.pod_network_interfaces.find_by(name: "wlan0").wireless

    # The same report again: no write at all.
    writes = 0
    ActiveSupport::Notifications.subscribed(->(_, _, _, _, payload) { writes += 1 if payload[:sql] =~ /\A(INSERT|UPDATE|DELETE)/i }, "sql.active_record") do
      client.sync_network_interfaces(reported)
    end
    assert_equal 0, writes

    # One interface changes its IP, one disappears: one upsert and one delete.
    changed = [{ "name" => "eth0", "mac" => "aa:bb", "ips" => ["10.0.0.9"], "is_wlan" => false, "default" => true }]
    writes = 0
    ActiveSupport::Notifications.subscribed(->(_, _, _, _, payload) { writes += 1 if payload[:sql] =~ /\A(INSERT|UPDATE|DELETE)/i }, "sql.active_record") do
      client.sync_network_interfaces(changed)
    end
    assert_equal 2, writes
    assert_equal ["eth0"], client.pod_network_interfaces.reload.pluck(:name) # reload: a loaded association answers pluck from memory
    assert_equal ["10.0.0.9"], client.pod_network_interfaces.find_by(name: "eth0").ips
  end
end

class ClientStatusBroadcastTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  test "a pod going online tells its account's and the all-pods subscribers only its public status" do
    pod = clients(:pod1)

    pod.update!(online: true)

    status = { "id" => pod.id, "name" => "Pod 1", "online" => true, "test_requested" => false }
    assert_equal [status], pod_status_messages(accounts(:root))
    assert_equal [status], pod_status_messages(:all_pods)
    assert_empty pod_status_messages(accounts(:superaccount))
  end

  test "a pod with no account tells the all-pods subscribers its public status" do
    pod = clients(:no_account)

    pod.update!(test_requested: true)

    status = { "id" => pod.id, "name" => "Pod 2", "online" => false, "test_requested" => true }
    assert_equal [status], pod_status_messages(:all_pods)
  end

  private

  def pod_status_messages(audience)
    broadcasts(PodStatusChannel.broadcasting_for(audience)).map { |message| ActiveSupport::JSON.decode(message) }
  end
end
