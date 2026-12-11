ENV['RAILS_ENV'] ||= 'test'
require_relative "../config/environment"
require "rails/test_help"
require 'minitest/autorun'
require "websocket/driver"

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

  def verification_code(email, m_user: nil, device_id: nil, reason: :new_token)
    device_id = device_id || m_user&.device_id
    EmailVerificationCode.create!(mobile_user_device: m_user, email: email, device_id: device_id, reason: reason)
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
