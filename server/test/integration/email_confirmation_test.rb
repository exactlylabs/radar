require "test_helper"

class EmailConfirmationTest < ActionDispatch::IntegrationTest
  PASSWORD = "password1234"

  def sign_up_params(email)
    { user: { first_name: "New", last_name: "User", email: email, password: PASSWORD, terms: "on" } }
  end

  def confirmation_token_in(mail)
    mail.body.decoded[/confirmation_token=([\w-]+)/, 1]
  end

  def log_in(email, password: PASSWORD)
    post user_session_path, params: { user: { email: email, password: password } }
  end

  test "sign up sends a confirmation link and does not log the user in" do
    assert_emails 1 do
      post "/users/register", params: sign_up_params("new@example.com")
    end

    assert_redirected_to new_user_confirmation_path
    follow_redirect!
    assert_select "h1", "Confirm your email"
    assert_not User.find_by!(email: "new@example.com").confirmed?
    mail = ActionMailer::Base.deliveries.last
    assert_equal ["new@example.com"], mail.to
    assert_includes mail.body.decoded, "Hi, New User"
    get dashboard_path
    assert_redirected_to new_user_session_path
  end

  test "the confirmation page after sign up shows the email and sends a new link without asking for it" do
    post "/users/register", params: sign_up_params("new@example.com")
    follow_redirect!

    assert_select "input[type=email]", 0
    assert_select ".additional-text", /new@example\.com/
    assert_emails 1 do
      post user_confirmation_path
    end
    assert_equal ["new@example.com"], ActionMailer::Base.deliveries.last.to
    assert_redirected_to new_user_confirmation_path
  end

  test "a new user who logs in before clicking the link gets a new link without typing the email" do
    post "/users/register", params: sign_up_params("new@example.com")
    reset!

    log_in("new@example.com")
    follow_redirect!

    assert_select ".additional-text", /new@example\.com/
    assert_emails 1 do
      post user_confirmation_path
    end
    assert_equal ["new@example.com"], ActionMailer::Base.deliveries.last.to
  end

  test "the confirmation page without a log in never tells if an email has an account" do
    post "/users/register", params: sign_up_params("new@example.com")
    reset!

    get new_user_confirmation_path
    assert_select "input[type=email]", 0
    assert_select "a[href=?]", new_user_session_path

    assert_no_emails do
      post user_confirmation_path, params: { user: { email: "new@example.com" } }
    end
    answer_for_account = [response.location, flash[:notice]]
    post user_confirmation_path, params: { user: { email: "nobody@example.com" } }
    assert_equal answer_for_account, [response.location, flash[:notice]]
    assert_redirected_to new_user_session_path
  end

  test "a new user who logs in before clicking the confirmation link goes to the confirmation page" do
    post "/users/register", params: sign_up_params("new@example.com")

    log_in("new@example.com")

    assert_redirected_to new_user_confirmation_path
    follow_redirect!
    assert_select ".custom-alert", text: /#{Regexp.escape(I18n.t("devise.failure.unconfirmed"))}/
  end

  test "a wrong password for a new user who did not confirm stays on the login page" do
    post "/users/register", params: sign_up_params("new@example.com")

    log_in("new@example.com", password: "wrong-password")

    assert_response :ok
    assert_select "h1", "Log in"
  end

  test "a new user can log in after clicking the confirmation link" do
    post "/users/register", params: sign_up_params("new@example.com")

    get user_confirmation_path(confirmation_token: confirmation_token_in(ActionMailer::Base.deliveries.last))
    assert_redirected_to new_user_session_path
    log_in("new@example.com")

    assert_redirected_to dashboard_path
  end

  test "web sign up with a mobile user's email needs the confirmation link" do
    mobile_user("app@example.com")

    assert_emails 1 do
      post "/users/register", params: sign_up_params("app@example.com")
    end

    assert_redirected_to new_user_confirmation_path
    user = User.find_by!(email: "app@example.com")
    assert user.pods_access?
    assert_not user.confirmed?
    log_in("app@example.com")
    assert_redirected_to new_user_confirmation_path
    get user_confirmation_path(confirmation_token: confirmation_token_in(ActionMailer::Base.deliveries.last))
    log_in("app@example.com")
    assert_redirected_to dashboard_path
  end

  test "invite sign up with the invited email logs the user in without a confirmation link" do
    token = invite_token("Invited@Example.com")

    assert_no_emails do
      post "/users/register_from_invite", params: sign_up_params("invited@example.com").merge(token: token)
    end

    assert_redirected_to dashboard_path(invite: true)
    assert User.find_by!(email: "invited@example.com").confirmed?
  end

  test "invite sign up with another email sends a confirmation link and joins the account" do
    token = invite_token("invited@example.com")

    assert_emails 1 do
      post "/users/register_from_invite", params: sign_up_params("other@example.com").merge(token: token)
    end

    assert_redirected_to new_user_confirmation_path
    follow_redirect!
    assert_select ".additional-text", /other@example\.com/
    user = User.find_by!(email: "other@example.com")
    assert_not user.confirmed?
    assert UsersAccount.exists?(user: user, account: accounts(:root))
    get dashboard_path
    assert_redirected_to new_user_session_path
  end

  test "invite log in with an account that was never confirmed goes to the confirmation page" do
    post "/users/register", params: sign_up_params("new@example.com")
    token = invite_token("invited@example.com")

    post "/users/sign_in_from_invite", params: { user: { email: "new@example.com", password: PASSWORD }, token: token }, headers: { "Accept" => "*/*" }

    assert_redirected_to new_user_confirmation_path
    assert_not UsersAccount.exists?(user: User.find_by!(email: "new@example.com"))
    reset!
    post "/users/sign_in_from_invite", params: { user: { email: "new@example.com", password: PASSWORD }, token: token }, headers: { "Accept" => "*/*" }
    follow_redirect!
    assert_select ".additional-text", /new@example\.com/
  end

  test "the confirmation email greets a user with no name by the email" do
    user = mobile_user("app@example.com")

    assert_emails 1 do
      user.update!(confirmed_at: nil)
    end

    assert_includes ActionMailer::Base.deliveries.last.body.decoded, "Hi, app@example.com"
  end

  test "changing the email keeps the old one until the new one is confirmed" do
    user = users(:user1)
    sign_in user

    assert_emails 1 do
      put update_user_email_path, params: { user: { email: "changed@example.com", current_password: "user1test1234" } }
    end

    user.reload
    assert_equal "user1@e.com", user.email
    assert_equal "changed@example.com", user.unconfirmed_email
    mail = ActionMailer::Base.deliveries.last
    assert_equal ["changed@example.com"], mail.to
    assert_includes mail.body.decoded, "Hi, User1 Test"
    get edit_user_registration_path
    assert_includes response.body, "changed@example.com"
  end
end
