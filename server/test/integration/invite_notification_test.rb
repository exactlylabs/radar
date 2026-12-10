require "test_helper"

class InviteNotificationTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  test "a new invite reaches the notifications of the user with the invited email" do
    UsersAccount.create!(user: users(:superuser1), account: accounts(:root), joined_at: Time.current)
    sign_in users(:superuser1)

    post invites_url, params: { invite: { first_name: "Test", last_name: "User", email: users(:user1).email, account_id: accounts(:root).id } }

    invite = Invite.find_by!(email: users(:user1).email)
    assert_broadcast_on NotificationsChannel.broadcasting_for("user1@e.com"),
      { type: "new_invite", account_name: "Root Account", account_id: accounts(:root).id, invite_id: invite.id }
  end
end
