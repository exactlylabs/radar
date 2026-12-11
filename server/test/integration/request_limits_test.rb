require "test_helper"

class RequestLimitsTest < ActionDispatch::IntegrationTest
  PROXY = "10.2.0.5"
  SIGN_IN_TRY = { user: { email: "nobody@example.com", password: "wrong" } }.freeze

  setup do
    travel_to Time.current.beginning_of_hour
  end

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

  private

  def sign_in_try(headers)
    post "/users/sign_in", params: SIGN_IN_TRY, headers: headers
  end

  def random_address
    "100.#{64 + SecureRandom.random_number(64)}.#{SecureRandom.random_number(256)}.#{SecureRandom.random_number(256)}"
  end

  def from(address)
    { "REMOTE_ADDR" => PROXY, "X-Forwarded-For" => address }
  end
end
