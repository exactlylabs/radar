require "test_helper"

class AccountSettingsTest < ActionDispatch::IntegrationTest
  PASSWORD = "user1test1234"
  TURBO_FORM = { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" }
  HTML_FORM = { "Accept" => "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" }

  def logs_in?(email, password)
    reset!
    post user_session_path, params: { user: { email: email, password: password } }
    response.location == dashboard_url
  end

  def change_email_with(current_password)
    put update_user_email_path, params: { user: { email: "changed@example.com", current_password: current_password } }, headers: TURBO_FORM
  end

  def change_password_with(current_password)
    put update_authed_user_password_path, params: { user: { current_password: current_password, password: "new-password", password_confirmation: "new-password" } }, headers: TURBO_FORM
  end

  def change_email_to(email)
    put update_user_email_path, params: { user: { email: email, current_password: PASSWORD } }, headers: TURBO_FORM
  end

  def email_change_answer(email)
    change_email_to(email)
    assert_response :redirect
    answer = [response.status, response.location, flash.to_h]
    follow_redirect!
    answer << without_csrf_tokens(response.body.gsub(email, ""))
  end

  { "email form" => :change_email_with, "password form" => :change_password_with }.each do |form, change|
    test "wrong current passwords on the #{form} lock the account at the maximum attempts" do
      sign_in users(:user1)

      User.maximum_attempts.times { send(change, "wrong-password") }

      assert users(:user1).reload.access_locked?
      assert_not logs_in?("user1@e.com", PASSWORD)
    end

    test "the right current password on the #{form} starts the count of wrong ones over" do
      sign_in users(:user1)
      (User.maximum_attempts - 1).times { send(change, "wrong-password") }
      send(change, PASSWORD)

      (User.maximum_attempts - 1).times { send(change, "wrong-password") }

      assert_not users(:user1).reload.access_locked?
    end

    test "blank current passwords on the #{form} answer like a wrong one and never lock the account" do
      sign_in users(:user1)

      User.maximum_attempts.times { send(change, "") }
      blank_answer = [response.status, without_csrf_tokens(response.body)]

      assert_not users(:user1).reload.access_locked?
      send(change, "wrong-password")
      assert_equal [response.status, without_csrf_tokens(response.body)], blank_answer
    end
  end

  test "the password form sends a logged-out visitor to the log in" do
    get edit_authed_user_password_path

    assert_redirected_to new_user_session_path
  end

  test "a logged-out change on the password form goes to the log in and changes nothing" do
    assert_no_changes -> { User.order(:id).pluck(:encrypted_password) } do
      assert_no_emails do
        change_password_with(PASSWORD)
      end
    end

    assert_redirected_to new_user_session_path
  end

  test "a logged-out change on the profile form goes to the log in and changes nothing" do
    assert_no_changes -> { User.order(:id).pluck(:first_name, :last_name) } do
      assert_no_difference -> { ActiveStorage::Attachment.count } do
        patch update_authed_name_and_avatar_path, params: { user: { first_name: "Renamed", last_name: "User", avatar: fixture_file_upload("avatar.png", "image/png") } }, headers: TURBO_FORM
      end
    end

    assert_redirected_to new_user_session_path
  end

  test "a logged-out change on the profile picture form goes to the log in and changes nothing" do
    assert_no_difference -> { ActiveStorage::Attachment.count } do
      patch update_authed_avatar_path, params: { user: { avatar: fixture_file_upload("avatar.png", "image/png") } }, headers: HTML_FORM
    end

    assert_redirected_to new_user_session_path
  end

  test "a logged-out name change goes to the log in and changes nothing" do
    assert_no_changes -> { User.order(:id).pluck(:first_name, :last_name) } do
      patch update_authed_user_name_path, params: { user: { first_name: "Renamed", last_name: "User" } }, headers: TURBO_FORM
    end

    assert_redirected_to new_user_session_path
  end

  test "the password form asks for the current password" do
    sign_in users(:user1)

    get edit_authed_user_password_path

    assert_select "turbo-frame#change_password_modal input[type=password][name=?]", "user[current_password]"
  end

  test "the email form asks for the current password" do
    sign_in users(:user1)

    get edit_user_email_path

    assert_select "input[type=password][name=?]", "user[current_password]"
  end

  test "the email form without the current password changes neither the password nor the email" do
    sign_in users(:user1)

    assert_no_emails do
      put update_user_email_path, params: { user: { email: "changed@example.com", password: "new-password", password_confirmation: "new-password" } }, headers: TURBO_FORM
    end

    user = users(:user1).reload
    assert_equal "user1@e.com", user.email
    assert_nil user.unconfirmed_email
    assert logs_in?("user1@e.com", PASSWORD)
    assert_not logs_in?("user1@e.com", "new-password")
  end

  test "the email form with a wrong current password changes nothing and says so" do
    sign_in users(:user1)

    assert_no_emails do
      put update_user_email_path, params: { user: { email: "changed@example.com", current_password: "wrong-password" } }, headers: TURBO_FORM
    end

    assert_includes response.body, "Oops! The current password is invalid."
    user = users(:user1).reload
    assert_equal "user1@e.com", user.email
    assert_nil user.unconfirmed_email
  end

  test "the email form with the current password changes no password" do
    sign_in users(:user1)

    put update_user_email_path, params: { user: { email: "changed@example.com", current_password: PASSWORD, password: "new-password", password_confirmation: "new-password" } }

    assert_equal "changed@example.com", users(:user1).reload.unconfirmed_email
    assert logs_in?("user1@e.com", PASSWORD)
  end

  test "the email form answers the same for an address that has a user and a new address" do
    sign_in users(:user1)

    answer_for_account = email_change_answer(users(:superuser1).email)

    assert_includes answer_for_account.last, "We sent a link to"
    assert_equal answer_for_account, email_change_answer("new@example.com")
  end

  test "the email form with an address that has a user changes nothing on that user and tells them" do
    owner = users(:superuser1)
    owner_row = owner.attributes
    sign_in users(:user1)

    assert_emails 1 do
      change_email_to("SuperUser1@E.com")
    end

    mail = ActionMailer::Base.deliveries.last
    assert_equal [owner.email], mail.to
    assert_includes mail.body.decoded, "Hi, SuperUser1 Test"
    assert_not_includes mail.body.decoded, "confirmation_token"
    assert_equal owner_row, owner.reload.attributes
    assert_equal "user1@e.com", users(:user1).reload.email
  end

  test "the email form says a blank or malformed email is invalid" do
    sign_in users(:user1)

    ["", "not-an-email"].each do |email|
      assert_no_emails do
        change_email_to(email)
      end

      assert_includes response.body, "Oops! The email is invalid."
      assert_nil users(:user1).reload.unconfirmed_email
    end
  end

  test "the password form changes no email" do
    sign_in users(:user1)

    assert_no_emails do
      put update_authed_user_password_path, params: { user: { email: "changed@example.com", current_password: PASSWORD, password: "new-password", password_confirmation: "new-password" } }, headers: TURBO_FORM
    end

    user = users(:user1).reload
    assert_equal "user1@e.com", user.email
    assert_nil user.unconfirmed_email
    assert logs_in?("user1@e.com", "new-password")
  end
end
