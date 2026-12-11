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
    code = EmailVerificationCode.latest_for_device(device_id)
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

  test "when new code requested, expect the previous code refused" do
    device_id = SecureRandom.uuid
    previous_code = verification_code("test@email.com", device_id: device_id)
    post "/mobile_api/v1/authenticate/new_code", params: {email: "test@email.com", device_id: device_id}

    post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: previous_code.code }

    assert_response :unauthorized
    assert_equal({ "error" => "Validation code is invalid.", "error_code" => "invalid" }, @response.parsed_body)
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

  test "when new code requested, expect a six digit code" do
    device_id = SecureRandom.uuid
    post "/mobile_api/v1/authenticate/new_code", params: {email: "test@email.com", device_id: device_id}

    assert_match(/\A\d{6}\z/, EmailVerificationCode.latest_for_device(device_id).code)
  end

  test "when a code is entered, expect it accepted for ten minutes only" do
    freeze_time
    sent_at = Time.current
    early_device_id = SecureRandom.uuid
    late_device_id = SecureRandom.uuid
    early_code = verification_code("early@email.com", device_id: early_device_id)
    late_code = verification_code("late@email.com", device_id: late_device_id)

    travel_to sent_at + 9.minutes
    post "/mobile_api/v1/authenticate/get_token", params: { device_id: early_device_id, code: early_code.code }
    assert_response :success

    travel_to sent_at + 10.minutes + 1.second
    post "/mobile_api/v1/authenticate/get_token", params: { device_id: late_device_id, code: late_code.code }
    assert_response :unauthorized
    assert_equal({ "error" => "Validation code has expired.", "error_code" => "expired" }, @response.parsed_body)
  end

  test "when a code was entered wrong five times, expect the right code refused" do
    device_id = SecureRandom.uuid
    code = verification_code("test@email.com", device_id: device_id)
    code.update!(code: "123456")

    5.times do
      post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: "000000" }
      assert_response :unauthorized
    end
    post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: "123456" }

    assert_response :too_many_requests
    assert_equal({
      "error" => "Too many attempts with this code. Request a new code.", "error_code" => "too_many_attempts"
    }, @response.parsed_body)
    assert_nil MobileUserDevice.find_by_device_id(device_id)
  end

  test "when a device asked for codes for two emails, expect only the latest code accepted" do
    device_id = SecureRandom.uuid
    verification_code("first@email.com", device_id: device_id).update!(code: "111111")
    verification_code("second@email.com", device_id: device_id).update!(code: "222222")

    post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: "111111" }
    assert_response :unauthorized
    assert_nil User.find_by_email("first@email.com")

    post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: "222222" }
    assert_response :success
    assert_equal User.find_by_email("second@email.com"), MobileUserDevice.find_by_device_id(device_id).user
  end

  test "when five codes were sent to an email, expect the next refused with no email until an hour passed" do
    freeze_time
    5.times do
      post "/mobile_api/v1/authenticate/new_code", params: {email: "test@email.com", device_id: SecureRandom.uuid}
      assert_response :accepted
    end

    assert_no_emails do
      post "/mobile_api/v1/authenticate/new_code", params: {email: "test@email.com", device_id: SecureRandom.uuid}
    end
    assert_response :too_many_requests
    assert_equal({
      "error" => "Too many codes were sent to this email. Try again later.", "error_code" => "too_many_codes"
    }, @response.parsed_body)

    travel 1.hour + 1.second
    post "/mobile_api/v1/authenticate/new_code", params: {email: "test@email.com", device_id: SecureRandom.uuid}
    assert_response :accepted
  end

  test "when an email is written with capitals and spaces, expect it counted as one email" do
    ["test@email.com", "Test@Email.com", " test@email.com", "TEST@EMAIL.COM ", "\ttest@email.com\n"].each do |email|
      post "/mobile_api/v1/authenticate/new_code", params: {email: email, device_id: SecureRandom.uuid}
      assert_response :accepted
    end

    post "/mobile_api/v1/authenticate/new_code", params: {email: "tEsT@eMaIl.com", device_id: SecureRandom.uuid}
    assert_response :too_many_requests
  end

  test "when a code was asked for an email with capitals and spaces, expect the token for its user" do
    user = mobile_user("test@email.com")
    device_id = SecureRandom.uuid
    post "/mobile_api/v1/authenticate/new_code", params: {email: " Test@Email.com ", device_id: device_id}
    code = EmailVerificationCode.find_by(device_id: device_id)

    post "/mobile_api/v1/authenticate/get_token", params: { device_id: device_id, code: code.code }

    assert_response :success
    assert_equal user, MobileUserDevice.find_by_device_id(device_id).user
  end

  test "when new code requested with no device id or one that is not a uuid, expect a validation error and no email" do
    [{}, {device_id: ""}, {device_id: "not-a-uuid"}].each do |device_params|
      assert_no_emails do
        post "/mobile_api/v1/authenticate/new_code", params: {email: "test@email.com"}.merge(device_params)
      end

      assert_response :unprocessable_entity
      assert_equal({
        "errors" => {"device_id" => ["can't be blank"]}, "error_code" => "validation_error"
      }, @response.parsed_body)
    end
  end

  test "when token requested with no device id, expect the code refused" do
    code = verification_code("test@email.com", device_id: SecureRandom.uuid)

    assert_no_difference -> { MobileUserDevice.count } do
      post "/mobile_api/v1/authenticate/get_token", params: { code: code.code }
    end

    assert_response :unauthorized
    assert_equal({ "error" => "Validation code is invalid.", "error_code" => "invalid" }, @response.parsed_body)
  end

  test "when new code requested with no email, expect a validation error and nothing sent" do
    [{}, {email: ""}, {email: " "}].each do |email_params|
      assert_no_emails do
        post "/mobile_api/v1/authenticate/new_code", params: {device_id: SecureRandom.uuid}.merge(email_params)
      end

      assert_response :unprocessable_entity
      assert_equal({
        "errors" => {"email" => ["can't be blank"]}, "error_code" => "validation_error"
      }, @response.parsed_body)
    end
  end
end
