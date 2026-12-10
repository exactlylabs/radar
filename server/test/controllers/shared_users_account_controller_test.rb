require "test_helper"

class SharedUsersAccountControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user1)
    @account = accounts(:root)
    @member_account = Account.create!(name: "Member Account", account_type: :organization)
    @outside_account = Account.create!(name: "Outside Account", account_type: :organization)
    UsersAccount.create!(user: @user, account: @account, joined_at: Time.now)
    UsersAccount.create!(user: @user, account: @member_account, joined_at: Time.now)
    @shared_account = Account.create!(name: "Shared Account", account_type: :organization)
    SharedAccount.create!(original_account_id: @shared_account.id, shared_to_account_id: @account.id, shared_at: Time.now)
    sign_in @user
    cookies[:radar_current_account_id] = @account.id.to_s
  end

  test "account sharing shares the current account with an account the user can access" do
    post delegate_shared_users_accounts_path, params: { share_to: [@member_account.id] }

    assert_response :redirect
    assert_equal [@member_account.id], shared_to_account_ids
  end

  test "account sharing answers not found for an account the user cannot access and shares nothing" do
    assert_no_difference("SharedAccount.count") do
      assert_raises(ActiveRecord::RecordNotFound) do
        post delegate_shared_users_accounts_path, params: { share_to: [@member_account.id, @outside_account.id] }
      end
    end
  end

  test "account sharing keeps an existing share when saved again" do
    shared_at = 2.days.ago.change(usec: 0)
    SharedAccount.create!(original_account_id: @account.id, shared_to_account_id: @member_account.id, shared_at: shared_at)

    post delegate_shared_users_accounts_path, params: { share_to: [@member_account.id] }

    assert_response :redirect
    assert_equal [shared_at], SharedAccount.where(original_account_id: @account.id).pluck(:shared_at)
  end

  test "account sharing removes shares that are no longer selected" do
    SharedAccount.create!(original_account_id: @account.id, shared_to_account_id: @member_account.id, shared_at: Time.now)

    post delegate_shared_users_accounts_path

    assert_response :redirect
    assert_empty shared_to_account_ids
  end

  test "account sharing changes only shares to accounts the user can access" do
    SharedAccount.create!(original_account_id: @account.id, shared_to_account_id: @member_account.id, shared_at: Time.now)
    SharedAccount.create!(original_account_id: @account.id, shared_to_account_id: @outside_account.id, shared_at: Time.now)

    post delegate_shared_users_accounts_path

    assert_response :redirect
    assert_equal [@outside_account.id], shared_to_account_ids
  end

  test "a guest cannot share a shared account with more accounts" do
    cookies[:radar_current_account_id] = @shared_account.id.to_s

    assert_raises(ActiveRecord::RecordNotFound) do
      post delegate_shared_users_accounts_path, params: { share_to: [@account.id, @member_account.id] }
    end

    assert_equal [@account.id], shared_to_account_ids(@shared_account)
  end

  test "a guest cannot remove the share they reach a shared account through" do
    cookies[:radar_current_account_id] = @shared_account.id.to_s

    assert_raises(ActiveRecord::RecordNotFound) { post delegate_shared_users_accounts_path }

    assert_equal [@account.id], shared_to_account_ids(@shared_account)
  end

  test "a super user changes the sharing of an account they are not a member of" do
    sign_in users(:superuser1)
    cookies[:radar_current_account_id] = @shared_account.id.to_s

    post delegate_shared_users_accounts_path, params: { share_to: [@member_account.id] }

    assert_response :redirect
    assert_equal [@member_account.id], shared_to_account_ids(@shared_account)
  end

  private

  def shared_to_account_ids(account = @account)
    SharedAccount.where(original_account_id: account.id).pluck(:shared_to_account_id)
  end
end
