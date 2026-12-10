require "test_helper"

class EmailEnumerationTest < ActionDispatch::IntegrationTest
  test "password reset answers the same for an email with and without an account" do
    post user_password_path, params: { user: { email: users(:user1).email } }
    answer_for_account = [response.status, response.location, flash[:notice]]

    post user_password_path, params: { user: { email: "nobody@example.com" } }

    assert_equal answer_for_account, [response.status, response.location, flash[:notice]]
  end

  test "unlock answers the same for an email with and without an account" do
    users(:user1).lock_access!(send_instructions: false)
    post user_unlock_path, params: { user: { email: users(:user1).email } }
    answer_for_account = [response.status, response.location, flash[:notice]]

    post user_unlock_path, params: { user: { email: "nobody@example.com" } }

    assert_equal answer_for_account, [response.status, response.location, flash[:notice]]
  end
end
