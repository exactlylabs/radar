require "test_helper"
require "socket"

class RequestLimitsTest < ActionDispatch::IntegrationTest
  include RequestLimitsTestHelper

  PROXY = "10.2.0.5"
  SIGN_IN_TRY = { user: { email: "nobody@example.com", password: "wrong" } }.freeze

  test "sign-in tries from one address past four hundred in five minutes are refused" do
    address = random_address

    400.times do
      sign_in_try(from(address))
      assert_response :ok
    end
    sign_in_try(from(address))

    assert_response :too_many_requests
    assert_equal "300", response.headers["Retry-After"]
  end

  test "password reset emails asked from one address past two hundred in an hour are refused" do
    address = random_address

    200.times do |i|
      post "/users/password", params: { user: { email: "person#{i}@example.com" } }, headers: from(address)
      assert_response :redirect
    end
    assert_no_emails do
      post "/users/password", params: { user: { email: users(:user1).email } }, headers: from(address)
    end

    assert_response :too_many_requests
    assert_equal "3600", response.headers["Retry-After"]
  end

  test "mobile codes asked from one address past three hundred in an hour are refused, whatever the email" do
    address = random_address

    300.times do |i|
      post "/mobile_api/v1/authenticate/new_code", params: { email: "person#{i}@email.com", device_id: SecureRandom.uuid }, headers: from(address)
      assert_response :accepted
    end
    assert_no_emails do
      post "/mobile_api/v1/authenticate/new_code", params: { email: "person300@email.com", device_id: SecureRandom.uuid }, headers: from(address)
    end

    assert_response :too_many_requests
    assert_equal "3600", response.headers["Retry-After"]
  end

  test "fifty people behind one address each open their invite and sign in with one typo, and none is refused" do
    address = random_address

    50.times do |i|
      token = invite_token("person#{i}@example.com")
      get "/users/invite_sign_in", params: { token: token }, headers: from(address)
      assert_response :ok
      2.times do
        post "/users/sign_in_from_invite", params: { user: { email: "person#{i}@example.com", password: "wrong" }, token: token }, headers: from(address)
        assert_response :unprocessable_entity
      end
    end
  end

  test "fifty people behind one address each sign up after one refused try, and none is refused" do
    address = random_address

    50.times do |i|
      sign_up = { user: { first_name: "Person", last_name: "#{i}", email: "person#{i}@example.com", password: "password-#{i}", terms: "on" } }
      post "/users/register", params: { user: sign_up[:user].merge(password: "short") }, headers: from(address).merge("Accept" => "application/json")
      assert_response :unprocessable_entity
      post "/users/register", params: sign_up, headers: from(address)
      assert_response :redirect
    end
  end

  test "wrong passwords on the sign-in form lock the account at the maximum attempts, whatever the address" do
    User.maximum_attempts.times do
      post "/users/sign_in", params: { user: { email: users(:user1).email, password: "wrong" } }, headers: from(random_address)
      assert_response :ok
    end

    post "/users/sign_in", params: { user: { email: users(:user1).email, password: "user1test1234" } }, headers: from(random_address)

    assert_response :ok
    assert users(:user1).reload.access_locked?
  end

  test "after another address asks many resets and locks an account, the owner's reset and unlock asks still send their emails" do
    other = from(random_address)
    10.times { post "/users/password", params: { user: { email: users(:user1).email } }, headers: other }
    User.maximum_attempts.times { post "/users/sign_in", params: { user: { email: users(:user1).email, password: "wrong" } }, headers: other }
    assert users(:user1).reload.access_locked?
    owner = from(random_address)

    assert_emails(1) { post "/users/password", params: { user: { email: users(:user1).email } }, headers: owner }
    assert_emails(1) { post "/users/unlock", params: { user: { email: users(:user1).email } }, headers: owner }
  end

  test "a rule's refusals of addresses in one /24 send one Sentry event an hour, whatever the rule's window, naming the rule, its limit and window and the /24" do
    start = Time.current
    fill_counter("secret-checks/address", "100.64.3.7")
    fill_counter("secret-checks/address", "100.64.3.8")
    travel 5.minutes
    fill_counter("secret-checks/address", "100.64.3.7")
    travel 1.hour
    fill_counter("secret-checks/address", "100.64.3.7")
    travel_to start

    stages = sentry_events_in_app(<<~'RUBY')
      sign_in = ->(address) { app.post("/users/sign_in", params: { user: { email: "nobody@example.com", password: "wrong" } }, "REMOTE_ADDR" => "10.2.0.5", "HTTP_X_FORWARDED_FOR" => address).status }
      record.(sign_in.("100.64.3.7"))
      20.times { sign_in.("100.64.3.7") }
      record.(sign_in.("100.64.3.7"))
      record.(sign_in.("100.64.3.8"))
      travel 5.minutes
      record.(sign_in.("100.64.3.7"))
      travel 1.hour
      record.(sign_in.("100.64.3.7"))
    RUBY

    assert_equal [429] * 5, stages.map { |stage| stage["status"] }
    assert_equal [1, 1, 1, 1, 2], stages.map { |stage| stage["events"].size }
    reported = stages.last["events"].map { |event| [event["message"], event["level"], event["tags"]["request_limit_key"]] }
    assert_equal [["Request limit reached: secret-checks/address, 400 per 5 minutes", "warning", "100.64.3.0/24"]] * 2, reported
    assert_not_includes stages.to_json, "100.64.3.7"
  end

  test "a refused IPv6 address is reported to Sentry as its /48" do
    fill_counter("secret-checks/address", "2001:db8:aa:bb::")

    stages = sentry_events_in_app(<<~'RUBY')
      record.(app.post("/users/sign_in", "REMOTE_ADDR" => "10.2.0.5", "HTTP_X_FORWARDED_FOR" => "2001:db8:aa:bb:1:2:3:4").status)
    RUBY

    assert_equal [429], stages.map { |stage| stage["status"] }
    assert_equal ["2001:db8:aa::/48"], stages.last["events"].map { |event| event["tags"]["request_limit_key"] }
    assert_not_includes stages.to_json, "2001:db8:aa:bb"
  end

  test "a refusal's Sentry event holds the rule, its limit and window and the cut address, and no data of the request" do
    fill_counter("secret-checks/address", "100.64.3.7")
    fill_counter("secret-checks/address", "100.64.4.7")

    stages = sentry_events_in_app(<<~'RUBY')
      cookie = { "HTTP_COOKIE" => "_server_session=session-cookie-9012" }
      record.(app.put("/users/password", cookie.merge(
        "REMOTE_ADDR" => "10.2.0.5", "HTTP_X_FORWARDED_FOR" => "100.64.3.7",
        "HTTP_REFERER" => "http://www.example.com/users/password/edit?reset_password_token=reset-token-1234",
        params: { user: { reset_password_token: "reset-token-1234", password: "new-password-1234", password_confirmation: "new-password-1234" } }
      )).status)
      record.(app.post("/users/sign_in_from_invite", cookie.merge(
        "REMOTE_ADDR" => "10.2.0.5", "HTTP_X_FORWARDED_FOR" => "100.64.4.7",
        "HTTP_REFERER" => "http://www.example.com/users/invite_sign_in?token=invite-token-5678&email=invitee-5678@example.com",
        params: { token: "invite-token-5678", user: { email: "invitee-5678@example.com", password: "password-5678" } }
      )).status)
    RUBY

    assert_equal [429, 429], stages.map { |stage| stage["status"] }
    events = stages.last["events"]
    assert_equal [["Request limit reached: secret-checks/address, 400 per 5 minutes", { "request_limit_key" => "100.64.3.0/24" }],
                  ["Request limit reached: secret-checks/address, 400 per 5 minutes", { "request_limit_key" => "100.64.4.0/24" }]],
                 events.map { |event| [event["message"], event["tags"]] }
    events.each do |event|
      assert_nil event["request"]
      assert_empty event["user"].to_h
      assert_empty event.dig("breadcrumbs", "values").to_a
    end
    ["reset-token-1234", "invite-token-5678", "invitee-5678", "password-", "session-cookie-9012"].each do |value|
      assert_not_includes stages.to_json, value
    end
  end

  test "a refused sign-in from the sign-in page shows the Radar page that says how long to wait" do
    address = random_address
    fill_counter("secret-checks/address", address)

    sign_in_try(from(address).merge("Accept" => "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"))

    assert_response :too_many_requests
    assert_equal "300", response.headers["Retry-After"]
    assert_equal "text/html", response.media_type
    assert_select "img.public--logo"
    assert_select "p.public--card-content-title", "Too many requests."
    assert_select "p.public--card-content-description", "Please wait 5 minutes and try again."
  end

  test "a refused email change from its form's frame gets the wait message in that frame" do
    address = random_address
    fill_counter("email-changes/address", address)
    sign_in users(:user1)

    assert_no_emails do
      put "/users/edit_email", params: { user: { email: "new@example.com", current_password: "user1test1234" } },
                               headers: from(address).merge("Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml", "Turbo-Frame" => "change_email")
    end

    assert_response :too_many_requests
    assert_equal "3600", response.headers["Retry-After"]
    assert_equal "text/html", response.media_type
    assert_select "turbo-frame#change_email", "Too many requests. Please wait 60 minutes and try again."
  end

  test "a refused sign-up from the sign-up form gets how long to wait as its JSON error" do
    address = random_address
    fill_counter("sign-ups/address", address)

    post "/users/register", params: { user: { email: "person@example.com" } }, headers: from(address).merge("Accept" => "*/*")

    assert_response :too_many_requests
    assert_equal({ "error" => "Too many requests. Please wait 60 minutes and try again." }, response.parsed_body)
  end

  test "a refused widget request carries the CORS headers the widget API gives its site" do
    site = { "Origin" => "https://speedtest.example.com" }
    get "/client_api/v1/max_cost", headers: from(random_address).merge(site)
    assert_equal "https://speedtest.example.com", response.headers["Access-Control-Allow-Origin"]
    cors = response.headers.to_h.select { |name, _| name.start_with?("Access-Control-") }
    address = random_address
    fill_counter("widget-api/address", address)

    get "/client_api/v1/max_cost", headers: from(address).merge(site)

    assert_response :too_many_requests
    assert_equal cors, response.headers.to_h.select { |name, _| name.start_with?("Access-Control-") }
    assert_equal({ "error" => "Too many requests. Please wait 5 minutes and try again." }, response.parsed_body)
  end

  test "two visitors to a pod's public page each run a test, wait for its result and run another, three times in an hour, and none is refused" do
    pod = pod_requests("pod1")
    result = fixture_file_upload("result_with_lastServerMeasurement_on_download_and_upload.json", "application/json")

    2.times do
      visitor = from(random_address)
      3.times do
        post "/clients/pod1/run_public_test", headers: visitor
        assert_response :redirect
        assert clients(:pod1).reload.test_requested
        post "/clients/pod1/measurements", params: { client_secret: "pod1-secret", measurement: { style: "NDT7", interface: "eth0", wireless: "false", result: result } }, headers: pod
        assert_response :created
        assert_not clients(:pod1).reload.test_requested
      end
    end
  end

  test "a pod's public tests refused past its limit are reported to Sentry once, under the pod" do
    fill_counter("public-tests/pod", "pod1")

    stages = sentry_events_in_app(<<~'RUBY')
      3.times { record.(app.post("/clients/pod1/run_public_test", "REMOTE_ADDR" => "100.64.0.1").status) }
    RUBY

    assert_equal [429] * 3, stages.map { |stage| stage["status"] }
    reported = stages.last["events"].map { |event| [event["message"], event["tags"]["request_limit_key"]] }
    assert_equal [["Request limit reached: public-tests/pod, 6 per 1 hour", "pod1"]], reported
  end

  test "public tests of one pod past six in an hour are refused, whatever the address or path, and other pods still test" do
    ["/clients/pod1/run_public_test", "/pods/pod1/run_public_test", "/clients/%70od1/run_public_test", "/clients/pod1/run_public_test.html", "/pods/pod1/run_public_test/", "//clients/pod1/run_public_test"].each do |path|
      post path, headers: from(random_address)
      assert_not_equal 429, response.status, path
    end

    post "/clients/pod1/run_public_test", headers: from(random_address)
    assert_response :too_many_requests
    assert_equal "3600", response.headers["Retry-After"]

    post "/clients/pod2/run_public_test", headers: from(random_address)
    assert_response :redirect
  end

  test "public tests of pods that do not exist count per address, not per id, past sixty in an hour, and leave real pods alone" do
    7.times do
      assert_raises(ActiveRecord::RecordNotFound) { post "/clients/no-such-pod/run_public_test", headers: from(random_address) }
    end
    address = random_address
    fill_counter("unknown-pod-tests/address", address)

    post "/pods/no-such-pod-2/run_public_test", headers: from(address)
    assert_response :too_many_requests
    assert_equal "3600", response.headers["Retry-After"]

    post "/clients/pod1/run_public_test", headers: from(address)
    assert_response :redirect
  end

  test "public tests for ids no pod can have get the app's own answer and no error from the limits, count per address, and are refused past sixty" do
    ids = { "%FF" => "100.64.7.1", "%00" => "100.64.7.2" }
    ids.each_value { |address| fill_counter("unknown-pod-tests/address", address, short_by: 1) }

    stages = sentry_events_in_app(<<~RUBY)
      Rails.application.env_config["action_dispatch.show_exceptions"] = true
      #{ids.inspect}.each do |id, address|
        public_test = -> { app.post("/clients/\#{id}/run_public_test", "REMOTE_ADDR" => address).status }
        Rack::Attack.enabled = false
        record.(public_test.())
        Rack::Attack.enabled = true
        2.times { record.(public_test.()) }
      end
    RUBY

    answers = stages.each_with_index.map do |stage, i|
      new_events = stage["events"].drop(i.zero? ? 0 : stages[i - 1]["events"].size)
      [stage["status"], new_events.flat_map { |event| event.dig("exception", "values").to_a.map { |error| error["type"] } }]
    end
    invalid_text, nul_byte = answers.each_slice(3).to_a
    assert_equal [[400, []], [400, []], [429, []]], invalid_text
    assert_equal [nul_byte.first, nul_byte.first, [429, []]], nul_byte
  end

  test "a secret check sent as a form's POST for PUT is counted with the others" do
    address = random_address
    fill_counter("secret-checks/address", address)

    post "/users/edit_password", params: { _method: "put" }, headers: from(address)

    assert_response :too_many_requests
  end

  test "a pod's status, watchdog status, measurements and identity requests are never refused, even from an address past every limit" do
    pod = pod_requests("pod1")
    result = fixture_file_upload("result_with_lastServerMeasurement_on_download_and_upload.json", "application/json")
    fill_every_counter(address: pod["X-Forwarded-For"], pod: "pod1")

    post "/clients/pod1/status", params: { version: "1.0.0" }, headers: pod
    assert_response :ok
    post "/clients/pod1/watchdog_status", params: { version: "1.0.0" }, headers: pod
    assert_response :ok
    post "/clients/pod1/measurements", params: { client_secret: "pod1-secret", measurement: { style: "NDT7", interface: "eth0", wireless: "false", result: result } }, headers: pod
    assert_response :created
    get "/api/v1/clients/me", headers: pod
    assert_response :ok
  end

  test "pod registrations from an address past its limit are refused, whichever path registers them" do
    address = random_address
    fill_counter("pod-registrations/address", address)

    ["/api/v1/clients", "/clients", "/clients.json", "/pods", "/pods.json"].each do |path|
      post path, headers: from(address).merge("Accept" => "application/json")
      assert_response :too_many_requests, path
    end
  end

  test "with the limits' Redis unreachable, a request still goes through and its error goes to Sentry" do
    request_through_app = <<~RUBY
      require "sentry/test_helper"
      include Sentry::TestHelper
      Rack::Attack.enabled = true
      setup_sentry_test
      response = Rack::MockRequest.new(Rails.application).post("/users/sign_in", params: #{SIGN_IN_TRY.inspect}, "REMOTE_ADDR" => "#{random_address}")
      puts JSON.generate(status: response.status, reported: sentry_events.map { |event| extract_sentry_exceptions(event).last.type })
    RUBY

    result = run_in_app(request_through_app, redis_url: "redis://127.0.0.1:1")

    assert_equal 200, result["status"]
    assert_equal ["Redis::CannotConnectError"], result["reported"]
  end

  test "with the limits' Redis silent, requests sent at once each go through within three quarters of a second and send one Sentry event in all" do
    silent_redis = TCPServer.new("127.0.0.1", 0)
    requests_at_once = <<~RUBY
      require "sentry/test_helper"
      include Sentry::TestHelper
      setup_sentry_test
      app = Rack::MockRequest.new(Rails.application)
      app.post("/users/password", params: { user: { email: "warm-up@example.com" } })
      Rack::Attack.enabled = true
      clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      started = clock.call
      statuses = 5.times.map do |i|
        Thread.new { app.post("/users/password", params: { user: { email: "person\#{i}@example.com" } }, "REMOTE_ADDR" => "100.64.0.\#{i}").status }
      end.map(&:value)
      puts JSON.generate(statuses: statuses, seconds: clock.call - started, reported: sentry_events.size)
    RUBY

    result = run_in_app(requests_at_once, redis_url: "redis://127.0.0.1:#{silent_redis.addr[1]}")

    assert_equal [302] * 5, result["statuses"]
    assert_operator result["seconds"], :<, 0.75
    assert_equal 1, result["reported"]
  ensure
    silent_redis&.close
  end

  test "with the limits' Redis silent, its Sentry event holds the error and its message, and no data of the request" do
    silent_redis = TCPServer.new("127.0.0.1", 0)
    reset_with_token = <<~'RUBY'
      require "sentry/test_helper"
      include Sentry::TestHelper
      setup_sentry_test
      Rack::Attack.enabled = true
      response = Rack::MockRequest.new(Rails.application).put("/users/password",
        "REMOTE_ADDR" => "10.2.0.5", "HTTP_X_FORWARDED_FOR" => "100.64.3.7",
        "HTTP_REFERER" => "http://www.example.com/users/password/edit?reset_password_token=reset-token-1234",
        "HTTP_USER_AGENT" => "Agent/1.0 (person-5678@example.com)",
        "HTTP_COOKIE" => "_server_session=session-cookie-9012",
        params: { user: { reset_password_token: "reset-token-1234", password: "new-password-1234", password_confirmation: "new-password-1234" } })
      puts JSON.generate(status: response.status, events: sentry_events.map(&:to_json_compatible))
    RUBY

    result = run_in_app(reset_with_token, redis_url: "redis://:redis-password-4321@127.0.0.1:#{silent_redis.addr[1]}")

    assert_equal 200, result["status"]
    assert_equal 1, result["events"].size
    event = result["events"].first
    assert_equal ["Redis::TimeoutError", "Connection timed out (Redis::TimeoutError)"], event.dig("exception", "values").last.values_at("type", "value")
    assert_nil event["request"]
    assert_nil event["transaction"]
    assert_empty event["tags"].to_h
    assert_empty event["user"].to_h
    assert_empty event.dig("breadcrumbs", "values").to_a
    ["reset-token-1234", "person-5678", "session-cookie-9012", "new-password-1234", "redis-password-4321"].each do |value|
      assert_not_includes result.to_json, value
    end
  ensure
    silent_redis&.close
  end

  test "a sixth mobile code for one email in an hour gets the per-email answer, not the per-address cap" do
    address = random_address
    5.times do
      post "/mobile_api/v1/authenticate/new_code", params: { email: "test@email.com", device_id: SecureRandom.uuid }, headers: from(address)
      assert_response :accepted
    end

    post "/mobile_api/v1/authenticate/new_code", params: { email: "test@email.com", device_id: SecureRandom.uuid }, headers: from(address)

    assert_response :too_many_requests
    assert_equal "too_many_codes", response.parsed_body["error_code"]
  end

  test "a sixth try on a mobile code gets the per-code answer, not the per-address cap" do
    address = random_address
    device_id = SecureRandom.uuid
    verification_code("test@email.com", device_id: device_id).update!(code: "123456")
    5.times do
      post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: "000000" }, headers: from(address)
      assert_response :unauthorized
    end

    post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: "123456" }, headers: from(address)

    assert_response :too_many_requests
    assert_equal "too_many_attempts", response.parsed_body["error_code"]
  end

  private

  def pod_requests(unix_user)
    Client.find_by!(unix_user: unix_user).update!(secret: "#{unix_user}-secret")
    from(random_address).merge("Accept" => "application/json", "Authorization" => "ClientToken #{Base64.strict_encode64("#{unix_user}:#{unix_user}-secret")}")
  end

  def sign_in_try(headers)
    post "/users/sign_in", params: SIGN_IN_TRY, headers: headers
  end

  def from(address)
    { "REMOTE_ADDR" => PROXY, "X-Forwarded-For" => address }
  end
end
