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

  def sign_up(email, path: "/users/register", **params)
    post path, params: sign_up_params(email).deep_merge(params), headers: { "Accept" => "*/*" }
  end

  def sign_up_answer(email, path: "/users/register", **params)
    sign_up(email, path: path, **params)
    assert_response :redirect
    answer = [response.status, response.location, flash.to_h, response.cookies.keys.sort]
    follow_redirect!
    answer << without_csrf_tokens(response.body.gsub(email, ""))
    post user_confirmation_path
    answer + [response.status, response.location, flash.to_h]
  end

  def assert_owner_told(mail, owner)
    assert_equal [owner.email], mail.to
    assert_includes mail.body.decoded, "Hi, #{owner.first_name} #{owner.last_name}"
    assert_includes mail.body.decoded, new_user_session_url
    assert_includes mail.body.decoded, new_user_password_url
  end

  def assert_redirected_to_set_password
    assert_match %r{\A#{Regexp.escape(edit_user_password_url)}\?reset_password_token=[\w-]+\z}, response.location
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

  test "a new link after sign up keeps the password the sign up chose" do
    sign_up("new@example.com")
    follow_redirect!
    post user_confirmation_path

    get user_confirmation_path(confirmation_token: confirmation_token_in(ActionMailer::Base.deliveries.last))

    assert_redirected_to new_user_session_path
    log_in("new@example.com")
    assert_redirected_to dashboard_path
  end

  test "a second sign up with the email of a web user who never confirmed keeps neither password and the link sets one" do
    sign_up("first@example.com")
    reset!
    sign_up("first@example.com", user: { password: "second-password" })

    get user_confirmation_path(confirmation_token: confirmation_token_in(ActionMailer::Base.deliveries.last))

    assert_redirected_to_set_password
    log_in("first@example.com")
    assert_response :ok
    log_in("first@example.com", password: "second-password")
    assert_response :ok
  end

  test "the sign up form has no route that checks an email" do
    assert_raises(ActionController::RoutingError) do
      post "/users/check_email_uniqueness", params: { user: { email: users(:user1).email } }, headers: { "Accept" => "*/*" }
    end
  end

  test "sign up answers the same for a web user's email and a new email" do
    answer_for_account = sign_up_answer(users(:user1).email)
    reset!

    assert_equal answer_for_account, sign_up_answer("new@example.com")
  end

  test "sign up answers the same for a web user who never confirmed and a new email" do
    sign_up("first@example.com")
    reset!
    answer_for_account = sign_up_answer("first@example.com")
    reset!

    assert_equal answer_for_account, sign_up_answer("new@example.com")
  end

  test "sign up answers the same invalid password for a web user's email and a new email" do
    sign_up(users(:user1).email, user: { password: "short" })
    answer_for_account = [response.status, response.body]

    sign_up("new@example.com", user: { password: "short" })

    assert_equal answer_for_account, [response.status, response.body]
  end

  test "invite sign up answers an invalid password like sign up" do
    sign_up("new@example.com", user: { password: "short" })
    answer_of_sign_up = [response.status, response.body]

    sign_up("other@example.com", path: "/users/register_from_invite", token: invite_token("invited@example.com"), user: { password: "short" })

    assert_equal answer_of_sign_up, [response.status, response.body]
    assert_response :unprocessable_entity
    assert_includes response.parsed_body["error"].keys, "password"
  end

  test "sign up with a web user's email changes nothing on that user and tells the owner" do
    owner = users(:user1)

    assert_emails 1 do
      sign_up("USER1@e.com")
    end

    assert_owner_told(ActionMailer::Base.deliveries.last, owner)
    log_in(owner.email)
    assert_response :ok
    log_in(owner.email, password: "user1test1234")
    assert_redirected_to dashboard_path
  end

  test "a new link after a sign up with a web user's email tells the owner again" do
    owner = users(:user1)
    sign_up(owner.email)
    follow_redirect!

    assert_emails 1 do
      post user_confirmation_path
    end

    assert_owner_told(ActionMailer::Base.deliveries.last, owner)
  end

  test "invite sign up with a web user's email answers like a new email, joins nothing and keeps the invite" do
    owner = users(:user1)
    token = invite_token("invited@example.com")

    answer_for_account = nil
    assert_emails 2 do
      answer_for_account = sign_up_answer(owner.email, path: "/users/register_from_invite", token: token)
    end

    ActionMailer::Base.deliveries.last(2).each { |mail| assert_owner_told(mail, owner) }
    assert_not UsersAccount.exists?(user: owner)
    get "/users/invite_sign_up", params: { token: token }
    assert_response :ok
    reset!
    assert_equal answer_for_account, sign_up_answer("other@example.com", path: "/users/register_from_invite", token: invite_token("invited2@example.com"))
  end

  test "invite sign up with the invited email of a web user tells the owner and does not log in" do
    owner = users(:user1)
    token = invite_token(owner.email)

    assert_emails 1 do
      sign_up(owner.email, path: "/users/register_from_invite", token: token)
    end

    assert_redirected_to new_user_confirmation_path
    assert_owner_told(ActionMailer::Base.deliveries.last, owner)
    assert_not UsersAccount.exists?(user: owner)
    get dashboard_path
    assert_redirected_to new_user_session_path
    log_in(owner.email, password: "user1test1234")
    assert_redirected_to dashboard_path
  end

  test "web sign up with a mobile user's email needs the confirmation link, then the owner sets a password" do
    mobile_user("app@example.com")

    assert_emails 1 do
      sign_up("app@example.com")
    end

    assert_redirected_to new_user_confirmation_path
    get user_confirmation_path(confirmation_token: confirmation_token_in(ActionMailer::Base.deliveries.last))
    assert_redirected_to_set_password
    reset_password_token = Rack::Utils.parse_query(URI(response.location).query)["reset_password_token"]
    follow_redirect!
    assert_select "h1", "Change your password"
    log_in("app@example.com")
    assert_response :ok
    put user_password_path, params: { user: { reset_password_token: reset_password_token, password: "owner-password", password_confirmation: "owner-password" } }
    assert_redirected_to dashboard_path
    reset!
    log_in("app@example.com", password: "owner-password")
    assert_redirected_to dashboard_path
  end

  test "every click on the link of a user who has no password leads to setting one until it is set" do
    mobile_user("app@example.com")
    sign_up("app@example.com")
    confirmation_token = confirmation_token_in(ActionMailer::Base.deliveries.last)
    get user_confirmation_path(confirmation_token: confirmation_token)

    get user_confirmation_path(confirmation_token: confirmation_token)

    assert_redirected_to_set_password
    reset_password_token = Rack::Utils.parse_query(URI(response.location).query)["reset_password_token"]
    put user_password_path, params: { user: { reset_password_token: reset_password_token, password: "owner-password", password_confirmation: "owner-password" } }
    assert_redirected_to dashboard_path
    reset!
    get user_confirmation_path(confirmation_token: confirmation_token)
    assert_response :ok
    assert_includes response.body, I18n.t("errors.messages.already_confirmed")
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

  test "the link of an email change confirms its email when another change was saved in between" do
    user = users(:user1)
    sign_in user
    put update_user_email_path, params: { user: { email: "first@example.com", current_password: "user1test1234" } }
    loaded_before_the_other_change = User.find(user.id)
    put update_user_email_path, params: { user: { email: "second@example.com", current_password: "user1test1234" } }

    loaded_before_the_other_change.update_with_password(email: "first@example.com", current_password: "user1test1234")

    mail = ActionMailer::Base.deliveries.last
    assert_equal ["first@example.com"], mail.to
    get user_confirmation_path(confirmation_token: confirmation_token_in(mail))
    assert_equal "first@example.com", user.reload.email
  end
end
