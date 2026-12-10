require "test_helper"

class InvitesControllersTest < ActionDispatch::IntegrationTest
  setup do
    @invite = invites(:one)
    @user = users(:superuser1)
    @joined_account = accounts(:root)
    UsersAccount.create(user: @user, account: @joined_account, joined_at: Time.now)
    @shared_account = Account.create!(name: "Shared Account", account_type: :organization)
    @core_account = Account.create!(name: "Core Account", account_type: :organization)
    @member = users(:user1)
    @guest = User.create!(first_name: "Guest", last_name: "User", email: "guest@members.test", password: "password1234", confirmed_at: Time.current)
    UsersAccount.create!(user: @member, account: @shared_account, joined_at: Time.now)
    UsersAccount.create!(user: @guest, account: @core_account, joined_at: Time.now)
    SharedAccount.create!(original_account_id: @shared_account.id, shared_to_account_id: @core_account.id, shared_at: Time.now)
    @sent_at = 2.days.ago.change(usec: 0)
    @shared_invite = Invite.create!(first_name: "Pending", last_name: "Invite", email: "pending@members.test", account: @shared_account, sent_at: @sent_at)

    sign_in @user
  end

  test "should not create invite with blank fields" do
    assert_no_difference('Invite.count') do
      post invites_url, params: { invite: { first_name: '', last_name: '', email: '' } }
    end
    assert_response :unprocessable_entity
  end

  test "should not create invite if already exists" do
    assert_no_difference('Invite.count') do
      post invites_url, params: { invite: { first_name: 'Test', last_name: 'User', email: @invite.email, account_id: @joined_account.id } }
    end
    assert_response :unprocessable_entity
  end

  test "should not create invite if user already added to account" do
    UsersAccount.create(user: @user, account: @invite.account, joined_at: Time.now) # Assuming you have a relationship between User and Account
    assert_no_difference('Invite.count') do
      post invites_url, params: { invite: { first_name: 'Test', last_name: 'User', email: @user.email, account_id: @joined_account.id } }
    end
    assert_response :unprocessable_entity
  end

  test "should create invite" do
    assert_difference('Invite.count') do
      post invites_url, params: { invite: { first_name: 'Test', last_name: 'User', email: 'test@example.com', account_id: accounts(:root).id } }
    end
    assert_response :redirect
  end

  test "a guest cannot invite into a shared account they are viewing" do
    browse_as @guest, @shared_account

    assert_no_difference("Invite.count") do
      assert_raises(ActiveRecord::RecordNotFound) { post invites_url, params: new_invite_params }
    end
  end

  test "a guest cannot invite into a shared account from all accounts" do
    browse_as @guest, -1

    assert_no_difference("Invite.count") do
      assert_raises(ActiveRecord::RecordNotFound) do
        post invites_url, params: new_invite_params(account_id: @shared_account.id)
      end
    end
  end

  test "a guest cannot open the invite form of a shared account" do
    browse_as @guest, @shared_account

    assert_raises(ActiveRecord::RecordNotFound) { get invite_modal_invites_path }
  end

  test "a guest cannot resend an invite of a shared account" do
    browse_as @guest, @shared_account

    assert_raises(ActiveRecord::RecordNotFound) { post resend_invites_path(id: @shared_invite.id) }
    assert_equal @sent_at, @shared_invite.reload.sent_at
  end

  test "a member invites into their account" do
    browse_as @member, @shared_account

    post invites_url, params: new_invite_params

    assert_response :redirect
    assert_equal @shared_account, Invite.find_by!(email: "new@members.test").account
  end

  test "a member invites into their account from all accounts" do
    browse_as @member, -1

    post invites_url, params: new_invite_params(account_id: @shared_account.id)

    assert_response :redirect
    assert_equal @shared_account, Invite.find_by!(email: "new@members.test").account
  end

  test "a member opens the invite form of their account" do
    browse_as @member, @shared_account

    get invite_modal_invites_path

    assert_response :ok
  end

  test "a member resends an invite of their account" do
    browse_as @member, @shared_account

    post resend_invites_path(id: @shared_invite.id)

    assert_response :redirect
    assert_operator @shared_invite.reload.sent_at, :>, @sent_at
  end

  test "a super user invites into an account they are not a member of" do
    browse_as @user, @shared_account

    post invites_url, params: new_invite_params

    assert_response :redirect
    assert_equal @shared_account, Invite.find_by!(email: "new@members.test").account
  end

  test "a super user invites into an account they are not a member of from all accounts" do
    browse_as @user, -1

    post invites_url, params: new_invite_params(account_id: @shared_account.id)

    assert_response :redirect
    assert_equal @shared_account, Invite.find_by!(email: "new@members.test").account
  end

  test "a super user opens the invite form of an account they are not a member of" do
    browse_as @user, @shared_account

    get invite_modal_invites_path

    assert_response :ok
  end

  test "a super user resends an invite of an account they are not a member of" do
    browse_as @user, @shared_account

    post resend_invites_path(id: @shared_invite.id)

    assert_response :redirect
    assert_operator @shared_invite.reload.sent_at, :>, @sent_at
  end

  test "from all accounts the invite form lists only accounts the user is a member of" do
    browse_as @guest, -1

    get invite_modal_invites_path

    assert_response :ok
    assert_select "select[name=?] option[value=?]", "invite[account_id]", @core_account.id.to_s
    assert_select "select[name=?] option[value=?]", "invite[account_id]", @shared_account.id.to_s, count: 0
  end

  test "from all accounts the invite form lists accounts a super user is not a member of" do
    browse_as @user, -1

    get invite_modal_invites_path

    assert_response :ok
    assert_select "select[name=?] option[value=?]", "invite[account_id]", @core_account.id.to_s
    assert_select "select[name=?] option[value=?]", "invite[account_id]", @shared_account.id.to_s
  end

  test "pending invites panel opens for a user with no account" do
    sign_in User.create!(first_name: "No", last_name: "Account", email: "no-account@members.test", password: "password1234", confirmed_at: Time.current)

    get pending_invites_panel_path

    assert_response :ok
  end

  test "pending invites panel opens for a guest viewing a shared account" do
    browse_as @guest, @shared_account

    get pending_invites_panel_path

    assert_response :ok
  end

  private

  def browse_as(user, account)
    sign_in user
    cookies[:radar_current_account_id] = (account == -1 ? -1 : account.id).to_s
  end

  def new_invite_params(account_id: nil)
    { invite: { first_name: "New", last_name: "Invitee", email: "new@members.test", account_id: account_id }.compact }
  end
end
