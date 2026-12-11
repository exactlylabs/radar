ENV['RAILS_ENV'] ||= 'test'
require_relative "../config/environment"
require "rails/test_help"
require 'minitest/autorun'
require "websocket/driver"
require "open3"

module RequestLimitsTestHelper
  extend ActiveSupport::Concern

  included do
    setup do
      Rack::Attack.enabled = true
      Rack::Attack.cache.prefix = "rack::attack:test-#{SecureRandom.hex(8)}"
      travel_to Time.current.beginning_of_hour
    end

    teardown do
      REDIS.scan_each(match: "#{Rack::Attack.cache.prefix}:*").each_slice(100) { |keys| REDIS.del(*keys) }
      Rack::Attack.cache.prefix = "rack::attack"
      Rack::Attack.enabled = false
    end
  end

  def random_address
    "100.#{64 + SecureRandom.random_number(64)}.#{SecureRandom.random_number(256)}.#{SecureRandom.random_number(256)}"
  end

  def fill_counter(throttle_name, key, short_by: 0)
    throttle = Rack::Attack.throttles.fetch(throttle_name)
    (throttle.limit - short_by).times { Rack::Attack.cache.count("#{throttle_name}:#{key}", throttle.period) }
  end

  def fill_every_counter(address:, pod:)
    Rack::Attack.throttles.each_key do |name|
      fill_counter(name, name.end_with?("/pod") ? pod : address)
    end
  end

  def run_in_app(script, redis_url: ENV.fetch("REDIS_URL", "redis://localhost:6379"))
    app_env = { "RAILS_ENV" => "test", "REDIS_URL" => redis_url, "DISABLE_SPRING" => "1", "RAILS_MAX_THREADS" => "5", "DB_MAX_POOL_SIZE" => "10" }
    output, errors, status = Bundler.with_original_env do
      Open3.capture3(app_env, "bin/rails", "runner", script, chdir: Rails.root.to_s)
    end
    assert status.success?, errors
    JSON.parse(output.lines.last)
  end

  # Sentry's test client outlives a test in the same process, so the steps run in a new one, from this test's time.
  def sentry_events_in_app(steps)
    run_in_app(<<~RUBY)
      require "sentry/test_helper"
      require "active_support/testing/time_helpers"
      include Sentry::TestHelper
      include ActiveSupport::Testing::TimeHelpers
      setup_sentry_test
      Rack::Attack.enabled = true
      Rack::Attack.cache.prefix = #{Rack::Attack.cache.prefix.inspect}
      travel_to Time.at(#{Time.current.to_i})
      app = Rack::MockRequest.new(Rails.application)
      stages = []
      record = ->(status) { stages << { "status" => status, "events" => sentry_events.map(&:to_json_compatible) } }
      ActiveRecord::Base.transaction do
        #{steps}
        raise ActiveRecord::Rollback
      end
      puts JSON.generate(stages)
    RUBY
  end
end

class ActiveSupport::TestCase
  # Run tests in parallel with specified workers
  parallelize(workers: :number_of_processors)

  # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
  fixtures :all

  # Add more helper methods to be used by all tests here...

  include Devise::Test::IntegrationHelpers
  include Warden::Test::Helpers

  def sign_in_as(user)
    sign_in(user)
  end

  def set_up_geocoder
    Geocoder::Lookup::Test.add_stub(
      "New Address",
      [
        {
          'coordinates'  => [0.0, 0.0],
          'address'      => 'New Address',
          'state'        => 'New State',
          'state_code'   => 'NS',
          'country'      => 'United States',
          'country_code' => 'US',
          'county'       => 'New County'
        }
      ]
    )

    Geocoder::Lookup::Test.add_stub(
      [0.0, 0.0],
      [
        {
          'coordinates'  => [0.0, 0.0],
          'address'      => 'New Address',
          'state'        => 'New State',
          'state_code'   => 'NS',
          'country'      => 'United States',
          'country_code' => 'US',
          'county'       => 'New County'
        }
      ]
    )
  end

  def mobile_user(email)
    User.create!(email: email, pods_access: false, confirmed_at: Time.current)
  end

  def mobile_user_device(email, device_id=nil)
    device_id = device_id || SecureRandom.uuid
    user = mobile_user(email)
    MobileUserDevice.create!(user: user, device_id: device_id)
  end

  def scan_session(m_user)
    MobileScanSession.create!(mobile_user_device: m_user)
  end

  def invite_token(email)
    secret = SecureRandom.alphanumeric(16)
    invite = Invite.create!(first_name: "Invited", last_name: "User", email: email, account: accounts(:root), sent_at: Time.current, token: secret)
    "#{invite.id}#{secret}"
  end

  def verification_code(email, device_id:)
    EmailVerificationCode.create!(email: email, device_id: device_id)
  end

  [:get, :post, :put, :patch, :delete].each do |method|
    define_method "mobile_#{method}" do |m_user, url, **params|
      headers = params.fetch(:headers, {}).merge({"Authorization": "Bearer #{m_user.token}"})
      send(method, url, headers: headers, **params.except(:headers))
    end
  end

  def serialize_datetime(dt)
    dt.in_time_zone("UTC").strftime("%Y-%m-%dT%H:%M:%S.%LZ")
  end

  def without_csrf_tokens(page)
    page.gsub(/(name="authenticity_token" value=|name="csrf-token" content=)"[^"]+"/, '\1""')
  end

  def broadcast_streams(&block)
    streams = []
    ActiveSupport::Notifications.subscribed(->(*, payload) { streams << payload[:broadcasting] }, "broadcast.action_cable", &block)
    streams
  end

  WEBSOCKET_UPGRADE = { "Connection" => "Upgrade", "Upgrade" => "websocket", "Sec-WebSocket-Key" => "dGhlIHNhbXBsZSBub25jZQ==", "Sec-WebSocket-Version" => "13" }

  def socket_request(path, headers)
    env = Rack::MockRequest.env_for(path, "HTTP_HOST" => "example.org")
    ActionDispatch::Http::Headers.from_hash(env).merge!(headers)
    env
  end

  def upgrade_status(server, path, headers)
    env = socket_request(path, WEBSOCKET_UPGRADE.merge(headers))
    assert ::WebSocket::Driver.websocket?(env)
    server.call(env).first
  end
end
