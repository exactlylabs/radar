require "test_helper"

class UsersAccountControllerTest < ActionDispatch::IntegrationTest
  setup do
    @account = accounts(:root)
    @user = users(:user1)
    UsersAccount.create!(user: @user, account: @account, joined_at: Time.now)
    @zed_row = add_member("zed", "zed@members.test")
    add_member("Amy", "amy@members.test")
    add_member("mia", "mia@members.test")
    @invite = add_invite("invitee@members.test")
    @shared_account = Account.create!(name: "Shared Account", account_type: :organization)
    SharedAccount.create!(original_account_id: @shared_account.id, shared_to_account_id: @account.id, shared_at: Time.now)
    @shared_member_row = add_member("Shared", "shared@members.test", @shared_account)
    @shared_invite = add_invite("shared-invitee@members.test", @shared_account)
    sign_in @user
  end

  test "members list sorts by first name ascending for asc in any case" do
    ["asc", "ASC", "Asc"].each do |order|
      get users_account_index_path, params: { order: order, status: "joined" }

      assert_response :ok
      assert_equal ["amy@members.test", "mia@members.test", "zed@members.test"], member_emails_in_page_order
    end
  end

  test "members list sorts by first name descending for desc in any case" do
    ["desc", "DESC"].each do |order|
      get users_account_index_path, params: { order: order, status: "joined" }

      assert_response :ok
      assert_equal ["zed@members.test", "mia@members.test", "amy@members.test"], member_emails_in_page_order
    end
  end

  test "members list answers bad request for an order other than asc or desc" do
    ["asc nulls first", "desc, users.id", "sideways", ["asc"]].each do |order|
      get users_account_index_path, params: { order: order }

      assert_response :bad_request, "order=#{order.inspect}"
    end
  end

  test "a guest cannot open the sharing page of a shared account" do
    cookies[:radar_current_account_id] = @shared_account.id.to_s

    assert_raises(ActiveRecord::RecordNotFound) { get users_account_shared_path }
  end

  test "a member opens the sharing page of their account" do
    cookies[:radar_current_account_id] = @account.id.to_s

    get users_account_shared_path

    assert_response :ok
  end

  test "a super user opens the sharing page of an account they are not a member of" do
    sign_in users(:superuser1)
    cookies[:radar_current_account_id] = @shared_account.id.to_s

    get users_account_shared_path

    assert_response :ok
  end

  test "a guest cannot remove a member of a shared account" do
    cookies[:radar_current_account_id] = @shared_account.id.to_s

    assert_raises(ActiveRecord::RecordNotFound) { delete users_account_path(@shared_member_row, type: "UsersAccount") }

    assert UsersAccount.exists?(@shared_member_row.id)
  end

  test "a guest cannot remove a pending invite of a shared account" do
    cookies[:radar_current_account_id] = @shared_account.id.to_s

    assert_raises(ActiveRecord::RecordNotFound) { delete users_account_path(@shared_invite, type: "Invite") }

    assert Invite.exists?(@shared_invite.id)
  end

  test "a guest cannot remove a member of a shared account from all accounts" do
    cookies[:radar_current_account_id] = "-1"

    assert_raises(ActiveRecord::RecordNotFound) { delete users_account_path(@shared_member_row, type: "UsersAccount") }

    assert UsersAccount.exists?(@shared_member_row.id)
  end

  test "a guest cannot bulk remove members or invites of a shared account" do
    cookies[:radar_current_account_id] = @shared_account.id.to_s

    assert_raises(ActiveRecord::RecordNotFound) { bulk_remove([@shared_member_row], [@shared_invite]) }

    assert UsersAccount.exists?(@shared_member_row.id)
    assert Invite.exists?(@shared_invite.id)
  end

  test "a bulk remove from all accounts that includes a shared account's members removes nothing" do
    cookies[:radar_current_account_id] = "-1"

    assert_raises(ActiveRecord::RecordNotFound) do
      bulk_remove([@zed_row, @shared_member_row], [@invite, @shared_invite])
    end

    assert UsersAccount.exists?(@zed_row.id)
    assert UsersAccount.exists?(@shared_member_row.id)
    assert Invite.exists?(@invite.id)
    assert Invite.exists?(@shared_invite.id)
  end

  test "a member removes a member and a pending invite of their account" do
    cookies[:radar_current_account_id] = @account.id.to_s

    delete users_account_path(@zed_row, type: "UsersAccount")
    delete users_account_path(@invite, type: "Invite")

    assert_not UsersAccount.exists?(@zed_row.id)
    assert_not Invite.exists?(@invite.id)
  end

  test "a member removes a member of their account from all accounts" do
    cookies[:radar_current_account_id] = "-1"

    delete users_account_path(@zed_row, type: "UsersAccount")

    assert_not UsersAccount.exists?(@zed_row.id)
  end

  test "a member bulk removes members and invites of their account" do
    cookies[:radar_current_account_id] = @account.id.to_s

    bulk_remove([@zed_row], [@invite])

    assert_response :ok
    assert_not UsersAccount.exists?(@zed_row.id)
    assert_not Invite.exists?(@invite.id)
  end

  test "a member bulk removes members and invites of their account from all accounts" do
    cookies[:radar_current_account_id] = "-1"

    bulk_remove([@zed_row], [@invite])

    assert_response :ok
    assert_not UsersAccount.exists?(@zed_row.id)
    assert_not Invite.exists?(@invite.id)
  end

  test "a super user removes members and invites of an account they are not a member of" do
    sign_in users(:superuser1)
    cookies[:radar_current_account_id] = @shared_account.id.to_s

    delete users_account_path(@shared_member_row, type: "UsersAccount")
    bulk_remove([], [@shared_invite])

    assert_not UsersAccount.exists?(@shared_member_row.id)
    assert_not Invite.exists?(@shared_invite.id)
  end

  test "a super user bulk removes members and invites of an account they are not a member of from all accounts" do
    sign_in users(:superuser1)
    cookies[:radar_current_account_id] = "-1"

    bulk_remove([@shared_member_row], [@shared_invite])

    assert_response :ok
    assert_not UsersAccount.exists?(@shared_member_row.id)
    assert_not Invite.exists?(@shared_invite.id)
  end

  private

  def add_member(first_name, email, account = @account)
    member = User.create!(first_name: first_name, last_name: "Member", email: email, password: "password1234", confirmed_at: Time.current)
    UsersAccount.create!(user: member, account: account, joined_at: Time.now)
  end

  def add_invite(email, account = @account)
    Invite.create!(first_name: "Pending", last_name: "Invitee", email: email, account: account, sent_at: Time.now)
  end

  def bulk_remove(member_rows, invites)
    delete bulk_delete_users_account_index_path,
      params: { users_ids: member_rows.map(&:id).to_json, invites_ids: invites.map(&:id).to_json },
      headers: { "Accept" => "text/vnd.turbo-stream.html" }
  end

  def member_emails_in_page_order
    emails = ["amy@members.test", "mia@members.test", "zed@members.test"]
    emails.select { |email| response.body.include?(email) }.sort_by { |email| response.body.index(email) }
  end
end
