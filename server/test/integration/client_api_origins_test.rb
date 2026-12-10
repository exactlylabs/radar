require 'test_helper'

class ClientApiOriginsTest < ActionDispatch::IntegrationTest
  SPEEDTEST_ORIGIN = "https://speedtest.example.com"
  OTHER_ORIGIN = "https://other.example.com"

  test "when the origin is a speedtest app origin, expect it echoed" do
    get "/client_api/v1/max_cost", headers: { "Origin" => SPEEDTEST_ORIGIN }

    assert_response :success
    assert_equal SPEEDTEST_ORIGIN, response.headers["Access-Control-Allow-Origin"]
  end

  test "when the origin is not a speedtest app origin, expect forbidden with no allowed origin" do
    get "/client_api/v1/max_cost", headers: { "Origin" => OTHER_ORIGIN }

    assert_nil response.headers["Access-Control-Allow-Origin"]
    assert_response :forbidden
  end

  test "when the request has no origin, expect it served" do
    get "/client_api/v1/max_cost"

    assert_response :success
    assert_nil response.headers["Access-Control-Allow-Origin"]
  end

  test "when the preflight origin is a speedtest app origin, expect it echoed" do
    options "/client_api/v1/speed_tests", headers: { "Origin" => SPEEDTEST_ORIGIN, "Access-Control-Request-Method" => "POST" }

    assert_response :no_content
    assert_equal SPEEDTEST_ORIGIN, response.headers["Access-Control-Allow-Origin"]
  end

  test "when the preflight origin is not a speedtest app origin, expect forbidden with no allowed origin" do
    options "/client_api/v1/speed_tests", headers: { "Origin" => OTHER_ORIGIN, "Access-Control-Request-Method" => "POST" }

    assert_nil response.headers["Access-Control-Allow-Origin"]
    assert_response :forbidden
  end
end
