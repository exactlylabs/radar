require "test_helper"

class InviteSignUpTest < ActionDispatch::IntegrationTest
  test "an invite whose token was set before still signs the invitee up into the account" do
    invite = Invite.create!(first_name: "Invited", last_name: "User", email: "invited@example.com", account: accounts(:root), sent_at: Time.current, token: "Xy7Kp2Qa9Rb4Tc6W")

    post "/users/register_from_invite", params: { user: { first_name: "Invited", last_name: "User", email: "invited@example.com", password: "password1234", terms: "on" }, token: "#{invite.id}Xy7Kp2Qa9Rb4Tc6W" }

    user = User.find_by(email: "invited@example.com")
    assert_redirected_to dashboard_path(invite: true)
    assert UsersAccount.exists?(user: user, account: accounts(:root))
  end
end
