require "test_helper"

class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  BROWSER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

  setup do
    @pod = clients(:pod1)
    @pod.update!(secret: "pod1-secret")
  end

  test "rejects a browser socket with no logged-in user" do
    assert_reject_connection { connect "/cable", **browser(nil) }
  end

  test "rejects a browser socket with no logged-in user that sends an account cookie" do
    cookies["radar_current_account_id"] = accounts(:root).id

    assert_reject_connection { connect "/cable", **browser(nil) }
  end

  test "rejects a socket with no User-Agent and no logged-in user" do
    assert_reject_connection { connect "/cable", headers: { "User-Agent" => nil }, env: { "warden" => warden(nil) } }
  end

  test "identifies a browser socket by its logged-in user" do
    connect "/cable", **browser(users(:user1))

    assert_equal users(:user1), connection.current_user
  end

  test "identifies a browser socket by the user its session holds" do
    connect "/cable", **browser_with_session(users(:user1))

    assert_equal users(:user1), connection.current_user
  end

  test "rejects a browser socket whose session user is locked" do
    users(:user1).lock_access!(send_instructions: false)

    assert_reject_connection { connect "/cable", **browser_with_session(users(:user1)) }
  end

  test "rejects a browser socket whose session user has not confirmed the email" do
    users(:user1).update!(confirmed_at: nil)

    assert_reject_connection { connect "/cable", **browser_with_session(users(:user1)) }
  end

  test "connects the pod agent handshake as its pod" do
    connect "/api/v1/clients/ws", headers: agent_handshake("pod1:pod1-secret")

    assert_equal @pod, connection.client
  end

  test "connects the pod watchdog handshake as its pod" do
    connect "/api/v1/clients/ws", headers: watchdog_handshake("pod1:pod1-secret")

    assert_equal @pod, connection.client
  end

  test "rejects a pod socket with no credential" do
    assert_reject_connection { connect "/api/v1/clients/ws", headers: agent_handshake(nil) }
  end

  test "rejects a pod socket whose credential is not Basic" do
    headers = agent_handshake(nil).merge("Authorization" => "Bearer pod1:pod1-secret")

    assert_reject_connection { connect "/api/v1/clients/ws", headers: headers }
  end

  test "rejects a pod socket with an empty Basic credential" do
    headers = agent_handshake(nil).merge("Authorization" => "Basic")

    assert_reject_connection { connect "/api/v1/clients/ws", headers: headers }
  end

  test "rejects a pod socket whose Basic credential has no secret" do
    assert_reject_connection { connect "/api/v1/clients/ws", headers: agent_handshake("pod1") }
  end

  test "rejects a pod agent socket with a wrong secret" do
    assert_reject_connection { connect "/api/v1/clients/ws", headers: agent_handshake("pod1:wrong") }
  end

  test "rejects a pod watchdog socket with a wrong secret" do
    assert_reject_connection { connect "/api/v1/clients/ws", headers: watchdog_handshake("pod1:wrong") }
  end

  test "rejects a pod socket for an unknown pod" do
    assert_reject_connection { connect "/api/v1/clients/ws", headers: agent_handshake("nopod:pod1-secret") }
  end

  test "rejects a pod socket with no credential even with a logged-in user" do
    assert_reject_connection do
      connect "/api/v1/clients/ws", headers: agent_handshake(nil), env: { "warden" => warden(users(:user1)) }
    end
  end

  test "checks the origin of a browser socket that sends Sec-Radar-Tool" do
    headers = { "User-Agent" => BROWSER_AGENT, "Origin" => "https://elsewhere.example", "Sec-Radar-Tool" => "true" }

    assert_not origin_allowed?("/cable", headers)
  end

  test "accepts a browser socket from the app's own origin" do
    assert origin_allowed?("/cable", "User-Agent" => BROWSER_AGENT, "Origin" => "http://example.org")
  end

  test "skips the origin check for the pod agent handshake" do
    assert origin_allowed?("/api/v1/clients/ws", agent_handshake("pod1:pod1-secret"))
  end

  test "skips the origin check for a pod that does not send Sec-Radar-Tool" do
    assert origin_allowed?("/api/v1/clients/ws", watchdog_handshake("pod1:pod1-secret").except("Sec-Radar-Tool"))
  end

  private

  def warden(user)
    Struct.new(:user).new(user)
  end

  def browser(user)
    { headers: { "User-Agent" => BROWSER_AGENT, "Origin" => "http://example.org" }, env: { "warden" => warden(user) } }
  end

  def browser_with_session(user)
    manager = Warden::Manager.new(nil) { |config| config.merge!(Devise.warden_config) }
    warden = Warden::Proxy.new({ "rack.session" => {} }, manager)
    warden.session_serializer.store(user, :user)
    browser(nil).merge(env: { "warden" => warden })
  end

  def agent_handshake(credential)
    {
      "User-Agent" => "RadarPodsAgent/1.6.0",
      "Sec-Radar-Tool" => "true",
      "Sec-Radar-Service-Started" => "true",
      "Authorization" => credential && "Basic #{credential}"
    }.compact
  end

  def watchdog_handshake(credential)
    {
      "User-Agent" => "RadarPodsWatchdog/1.6.0",
      "Sec-Radar-Tool" => "true",
      "Authorization" => credential && "Basic #{credential}"
    }.compact
  end

  def origin_allowed?(path, headers)
    env = Rack::MockRequest.env_for(path, "HTTP_HOST" => "example.org")
    ActionDispatch::Http::Headers.from_hash(env).merge!(headers)
    ApplicationCable::Connection.new(ActionCable.server, env).send(:allow_request_origin?)
  end
end
