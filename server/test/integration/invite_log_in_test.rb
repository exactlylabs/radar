require "test_helper"

class InviteLogInTest < ActionDispatch::IntegrationTest
  test "an email that has no account says the email or password is invalid" do
    token = invite_token("invited@example.com")

    post "/users/sign_in_from_invite", params: { user: { email: "nobody@example.com", password: "password1234" }, token: token }, headers: { "Accept" => "*/*" }

    assert_response :unprocessable_entity
    assert_equal "Invalid email or password.", response.parsed_body["msg"]
  end
end
