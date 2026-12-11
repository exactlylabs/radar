require "test_helper"

class ApplicationCable::MobileConnectionTest < ActiveSupport::TestCase
  test "accepts the mobile app's socket, which sends no Origin" do
    assert origin_allowed?({})
  end

  test "refuses a socket from another site" do
    assert_equal 404, upgrade_status(ActionCable.mobile_server, "/client_api/v1/ws", "Origin" => "https://elsewhere.example")
  end

  test "refuses a socket from the app's own site" do
    assert_equal 404, upgrade_status(ActionCable.mobile_server, "/client_api/v1/ws", "Origin" => "http://example.org")
  end

  private

  def origin_allowed?(headers)
    ApplicationCable::MobileConnection.new(ActionCable.mobile_server, socket_request("/client_api/v1/ws", headers)).send(:allow_request_origin?)
  end
end
