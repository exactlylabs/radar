require "test_helper"
require "minitest/mock"

class RequestLimitRulesTest < ActiveSupport::TestCase
  include RequestLimitsTestHelper

  RULES = {
    "secret-checks" => {
      limit: 400, window: 5.minutes, requests: [
        ["POST", "/users/sign_in"], ["POST", "/users/sign_in_from_invite"],
        ["GET", "/users/invite_sign_in"], ["GET", "/users/invite_sign_up"],
        ["PUT", "/users/password"], ["PATCH", "/users/password"],
        ["GET", "/users/confirmation"], ["GET", "/users/unlock"],
        ["PUT", "/users/edit_password"]
      ]
    },
    "email-changes" => {
      limit: 50, window: 1.hour, requests: [["PUT", "/users/edit_email"], ["PUT", "/users"], ["PATCH", "/users"]]
    },
    "sign-ups" => {
      limit: 300, window: 1.hour, requests: [["POST", "/users"], ["POST", "/users/register"], ["POST", "/users/register_from_invite"]]
    },
    "account-emails" => {
      limit: 200, window: 1.hour, requests: [["POST", "/users/password"], ["POST", "/users/confirmation"], ["POST", "/users/unlock"]]
    },
    "invites" => {
      limit: 200, window: 1.hour, requests: [["POST", "/invites"], ["POST", "/invites/resend"]]
    },
    "mobile-codes" => {
      limit: 300, window: 1.hour, requests: [["POST", "/mobile_api/v1/authenticate/new_code"]]
    },
    "mobile-code-tries" => {
      limit: 1000, window: 1.hour, requests: [["POST", "/mobile_api/v1/authenticate/get_token"]]
    },
    "map-tiles" => {
      limit: 5000, window: 10.seconds, requests: [["GET", "/client_api/v1/tiles/3/2/1"], ["GET", "/client_api/v1/tiles/12/1205/1539"]]
    },
    "address-lookups" => {
      limit: 3000, window: 5.minutes, requests: [
        ["POST", "/client_api/v1/geocode"], ["POST", "/client_api/v1/suggestions"], ["POST", "/client_api/v1/coordinates"],
        ["GET", "/client_api/v1/user_coordinates"], ["POST", "/geocode"], ["POST", "/reverse_geocode"], ["POST", "/suggestions"]
      ]
    },
    "widget-api" => {
      limit: 2000, window: 5.minutes, requests: [
        ["POST", "/client_api/v1/speed_tests"], ["PUT", "/client_api/v1/speed_tests/7"],
        ["GET", "/client_api/v1/tests_with_bounds"], ["GET", "/client_api/v1/max_cost"], ["POST", "/client_api/v1/sentry"]
      ]
    },
    "pod-registrations" => {
      limit: 300, window: 1.hour, requests: [
        ["POST", "/api/v1/clients"], ["POST", "/clients"], ["POST", "/clients.json"], ["POST", "/pods"], ["POST", "/pods.json"]
      ]
    },
    "get-started-forms" => {
      limit: 300, window: 10.minutes, requests: [["POST", "/get_started_modal_step_1_submit"], ["POST", "/get_started_modal_step_2_submit"]]
    }
  }.freeze

  UNLIMITED_REQUESTS = [
    ["GET", "/api/v1/clients/me"], ["POST", "/api/v1/clients/assign"], ["GET", "/api/v1/clients/ws"],
    ["POST", "/clients/r6789/status"], ["POST", "/clients/r6789/watchdog_status"], ["POST", "/clients/r6789/measurements"],
    ["GET", "/client_versions/1.2.3/distributions/pods/download"], ["GET", "/watchdog_versions/1.2.3/download"],
    ["GET", "/cable"], ["GET", "/client_api/v1/ws"], ["OPTIONS", "/client_api/v1/speed_tests"]
  ].freeze

  PROXY = "10.2.0.5"
  SECRET_CHECKS = RULES["secret-checks"][:limit]

  test "every request a rule lists is a route of the app" do
    unrouted = RULES.each_value.flat_map { |spec| spec[:requests] }.reject do |method, path|
      Rails.application.routes.recognize_path(path, method: method)
    rescue ActionController::RoutingError
      false
    end

    assert_empty unrouted
  end

  RULES.each do |rule, spec|
    spec => { limit:, window:, requests: }

    test "#{rule}: one address gets #{limit} requests, then only this rule's requests are refused until the window ends" do
      address = random_address

      requests.cycle.first(limit).each do |method, path|
        assert_equal 200, send_request(method, path, address).status, "#{method} #{path}"
      end

      requests.each do |method, path|
        response = send_request(method, path, address)
        assert_equal [429, window.to_i.to_s], [response.status, response["Retry-After"]], "#{method} #{path}"
      end
      RULES.except(rule).each_value do |other|
        method, path = other[:requests].first
        assert_equal 200, send_request(method, path, address).status, "#{method} #{path}"
      end
    end
  end

  test "pod, socket and preflight requests are never refused, even from an address and a pod past every limit" do
    address = random_address
    fill_every_counter(address: address, pod: "r6789")

    UNLIMITED_REQUESTS.each do |method, path|
      assert_equal 200, send_request(method, path, address).status, "#{method} #{path}"
    end
  end

  test "addresses a proxy forwards are counted apart" do
    refused_address = random_address
    SECRET_CHECKS.times { sign_in_try(PROXY, "HTTP_X_FORWARDED_FOR" => refused_address) }
    assert_equal 429, sign_in_try(PROXY, "HTTP_X_FORWARDED_FOR" => refused_address).status

    assert_equal 200, sign_in_try(PROXY, "HTTP_X_FORWARDED_FOR" => random_address).status
  end

  test "an address is counted as one whichever proxy forwards it" do
    address = random_address
    SECRET_CHECKS.times { sign_in_try(PROXY, "HTTP_X_FORWARDED_FOR" => address) }

    assert_equal 429, sign_in_try("10.2.0.6", "HTTP_X_FORWARDED_FOR" => address).status
  end

  test "IPv6 addresses in one /64 are counted as one" do
    prefix = "2001:db8:#{SecureRandom.hex(2)}:#{SecureRandom.hex(2)}"
    SECRET_CHECKS.times { sign_in_try("#{prefix}::1") }

    assert_equal 429, sign_in_try("#{prefix}:ffff:ffff:ffff:ffff").status
  end

  test "IPv6 addresses in different /64s of one /56 are counted apart" do
    site = "2001:db8:#{SecureRandom.hex(2)}:#{SecureRandom.hex(1)}"
    SECRET_CHECKS.times { sign_in_try("#{site}01::1") }
    assert_equal 429, sign_in_try("#{site}01::1").status

    assert_equal 200, sign_in_try("#{site}02::1").status
  end

  {
    "with a format suffix" => ["POST", "/users/sign_in.json"],
    "with a trailing slash" => ["POST", "/users/sign_in/"],
    "with a doubled slash" => ["POST", "http://example.org//users/sign_in"],
    "sent as HEAD for GET" => ["HEAD", "/users/confirmation"]
  }.each do |shape, (method, path)|
    test "a secret check #{shape} is counted with the others" do
      address = random_address
      SECRET_CHECKS.times { sign_in_try(address) }

      assert_equal 429, send_request(method, path, address).status
    end
  end

  test "a refused request writes one warning with its rule and key" do
    address = random_address
    RULES["account-emails"][:limit].times { send_request("POST", "/users/password", address) }
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    logger.formatter = ->(severity, _time, _program, line) { "#{severity} #{line}\n" }

    Rails.stub(:logger, logger) { send_request("POST", "/users/password", address) }

    assert_equal ["WARN Request limit reached: rule=account-emails/address key=#{address} POST /users/password\n"], log.string.lines
  end

  private

  def send_request(method, path, address, env = {})
    Rack::MockRequest.new(limited_app).request(method, path, env.merge("REMOTE_ADDR" => address))
  end

  def sign_in_try(address, env = {})
    send_request("POST", "/users/sign_in", address, env)
  end

  def limited_app
    @limited_app ||= Rack::Attack.new(->(_env) { [200, {}, ["ok"]] })
  end
end
