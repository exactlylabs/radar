require "test_helper"

class MobileAuthenticationApiTest < ActionDispatch::IntegrationTest
  test "when authenticate called, expect 202" do
    device_id = SecureRandom.uuid
    post "/mobile_api/v1/authenticate/new_code", params: {email: "test@email.com", device_id: device_id}  
    assert_response :accepted

  end

  test "when new code requested, expect code model created" do
    device_id = SecureRandom.uuid
    post "/mobile_api/v1/authenticate/new_code", params: {email: "test@email.com", device_id: device_id}  
    
    assert_response :accepted
    code = EmailVerificationCode.pending_new_token_for_device("test@email.com", device_id)
    assert code.present?
    assert_not_nil code.code
    assert !code.expired?
  end

  test "when new code requested, expect email sent" do
    device_id = SecureRandom.uuid
    assert_emails 1 do
      post "/mobile_api/v1/authenticate/new_code", params: {email: "test@email.com", device_id: device_id}  
    end
  end

  test "when new code requested, expect existing expired" do
    device_id = SecureRandom.uuid
    previous_code = verification_code("test@email.com", device_id: device_id)
    post "/mobile_api/v1/authenticate/new_code", params: {email: "test@email.com", device_id: device_id}  

    new_code = EmailVerificationCode.pending_new_token_for_device("test@email.com", device_id)
    previous_code.reload
    assert previous_code.expired?
    assert_not_equal new_code, previous_code
  end


  test "when code token requested, and code valid, expect success" do
    device_id = SecureRandom.uuid
    code = verification_code("test@email.com", device_id: device_id)

    post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: code.code }
    assert_response :success
    device = MobileUserDevice.find_by_device_id(device_id)
    assert_equal({ "token" => device.token }, @response.parsed_body)
  end

  test "when code token requested, and expired, expect error" do
    device_id = SecureRandom.uuid
    code = verification_code("test@email.com", device_id: device_id)
    code.update!(valid_until: Time.current)

    post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: code.code }
    assert_response :unauthorized

    assert_equal({ "error" => "Validation code has expired.", "error_code" => "expired" }, @response.parsed_body)
  end

  test "when code token requested, and invalid, expect error" do
    device_id = SecureRandom.uuid
    code = verification_code("test@email.com", device_id: device_id)
    code.update(code: '111111')
    
    post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: '000000' }
    assert_response :unauthorized

    assert_equal({ "error" => "Validation code is invalid.", "error_code" => "invalid" }, @response.parsed_body)
  end

  test "when token requested, expect user and session created" do
    device_id = SecureRandom.uuid
    code = verification_code("test@email.com", device_id: device_id)

    post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: code.code }

    user = User.find_by_email("test@email.com")
    assert user.present?
    assert !user.pods_access?

    device = MobileUserDevice.find_by(user: user, device_id: device_id)
    assert device.present?
    assert_not_nil device.token

    assert user.mobile_account_settings.present?
  end

  test "when token requested for a new email, expect user confirmed without a confirmation email" do
    device_id = SecureRandom.uuid
    code = verification_code("test@email.com", device_id: device_id)

    assert_no_emails do
      post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: code.code }
    end

    assert User.find_by_email("test@email.com").confirmed?
  end
end
