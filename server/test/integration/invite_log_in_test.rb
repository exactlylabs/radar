require "test_helper"

class InviteLogInTest < ActionDispatch::IntegrationTest
  def log_in_from_invite(token, email, password, accept: "*/*")
    post "/users/sign_in_from_invite", params: { user: { email: email, password: password }, token: token }, headers: { "Accept" => accept }
  end

  def invite_log_in_answers(token, email, password)
    log_in_from_invite(token, email, password)
    json_answer = [response.status, response.body]
    log_in_from_invite(token, email, password, accept: "text/html")
    json_answer + [response.status, response.location]
  end

  test "an email that has no account says the email or password is invalid" do
    token = invite_token("invited@example.com")

    log_in_from_invite(token, "nobody@example.com", "password1234")

    assert_response :unprocessable_entity
    assert_equal "Invalid email or password.", response.parsed_body["msg"]
  end

  test "wrong passwords lock the account at the maximum attempts" do
    token = invite_token("invited@example.com")
    User.maximum_attempts.times { log_in_from_invite(token, "user1@e.com", "wrong-password") }

    log_in_from_invite(token, "user1@e.com", "user1test1234")

    assert_response :unprocessable_entity
    assert_equal "Invalid email or password.", response.parsed_body["msg"]
    assert users(:user1).reload.access_locked?
    assert_not UsersAccount.exists?(user: users(:user1), account: accounts(:root))
  end

  test "a locked account, an email with no account and a wrong password get the same answer" do
    token = invite_token("invited@example.com")
    users(:user1).lock_access!(send_instructions: false)

    locked = invite_log_in_answers(token, "user1@e.com", "user1test1234")

    assert_equal [422, { "msg" => "Invalid email or password." }.to_json], locked.first(2)
    assert_equal locked, invite_log_in_answers(token, "nobody@example.com", "user1test1234")
    assert_equal locked, invite_log_in_answers(token, "superuser1@e.com", "wrong-password")
  end

  test "a blank password for a user counts no failed attempt and gets the answer of an email with no account" do
    token = invite_token("invited@example.com")

    blank_password = invite_log_in_answers(token, "user1@e.com", "")

    assert_equal 0, users(:user1).reload.failed_attempts
    assert_equal invite_log_in_answers(token, "nobody@example.com", ""), blank_password
  end

  test "a wrong password with another user logged in joins no one, and the invite still works" do
    token = invite_token("invited@example.com")
    other = User.create!(first_name: "Other", last_name: "User", email: "other@example.com", password: "password1234", confirmed_at: Time.current)
    sign_in other

    log_in_from_invite(token, "user1@e.com", "wrong-password")

    assert_response :unprocessable_entity
    assert_equal "Invalid email or password.", response.parsed_body["msg"]
    assert_not UsersAccount.exists?(user: other, account: accounts(:root))
    assert_not UsersAccount.exists?(user: users(:user1), account: accounts(:root))

    log_in_from_invite(token, "user1@e.com", "user1test1234")

    assert_redirected_to dashboard_path
    assert UsersAccount.exists?(user: users(:user1), account: accounts(:root))
  end

  test "a wrong password with another user's remember cookie joins no one and logs in only the remembered user" do
    token = invite_token("invited@example.com")
    other = User.create!(first_name: "Other", last_name: "User", email: "other@example.com", password: "password1234", confirmed_at: Time.current)
    post user_session_path, params: { user: { email: other.email, password: "password1234", remember_me: "1" } }
    remember_cookie = cookies["remember_user_token"]
    reset!
    cookies["remember_user_token"] = remember_cookie

    log_in_from_invite(token, "user1@e.com", "wrong-password")

    assert_response :unprocessable_entity
    assert_equal "Invalid email or password.", response.parsed_body["msg"]
    assert_not UsersAccount.exists?(user: other, account: accounts(:root))
    assert_not UsersAccount.exists?(user: users(:user1), account: accounts(:root))
    cookies.delete("remember_user_token")
    get edit_user_email_path
    assert_select "input[name=?][value=?]", "user[email]", other.email
  end
end
