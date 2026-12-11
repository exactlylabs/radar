require "test_helper"

class ApplicationCable::MobileConnectionTest < ActiveSupport::TestCase
  test "accepts the mobile app's socket, which sends no Origin" do
    assert origin_allowed?({})
  end

  test "refuses a socket from another site" do
    assert_not origin_allowed?("Origin" => "https://elsewhere.example")
  end

  test "refuses a socket from the app's own site" do
    assert_not origin_allowed?("Origin" => "http://example.org")
  end

  private

  def origin_allowed?(headers)
    env = Rack::MockRequest.env_for("/client_api/v1/ws", "HTTP_HOST" => "example.org")
    ActionDispatch::Http::Headers.from_hash(env).merge!(headers)
    ApplicationCable::MobileConnection.new(ActionCable.mobile_server, env).send(:allow_request_origin?)
  end
end
