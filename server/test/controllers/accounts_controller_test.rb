require "test_helper"

class AccountsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user1)
    @account = accounts(:root)
    @shared_with_user_account = Account.create!(name: "Shared With User Account", account_type: :organization)
    @outside_account = Account.create!(name: "Outside Account", account_type: :organization)
    UsersAccount.create!(user: @user, account: @account, joined_at: Time.now)
    SharedAccount.create!(original_account_id: @shared_with_user_account.id, shared_to_account_id: @account.id, shared_at: Time.now)
    sign_in @user
  end

  test "new account is shared with accounts the user can access" do
    post accounts_path, params: new_account_params([@account.id, @shared_with_user_account.id])

    assert_response :ok
    assert_equal "ok", response.parsed_body["status"]
    assert_equal [@account.id, @shared_with_user_account.id].sort, shared_to_account_ids_of("New Account")
  end

  test "new account answers not found for an account the user cannot access and creates nothing" do
    assert_no_difference(["Account.count", "UsersAccount.count", "SharedAccount.count"]) do
      assert_raises(ActiveRecord::RecordNotFound) do
        post accounts_path, params: new_account_params([@account.id, @outside_account.id])
      end
    end
  end

  test "onboarding account is shared with accounts the user can access" do
    post onboarding_account_accounts_path, params: new_account_params([@account.id, @shared_with_user_account.id]), headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_response :ok
    assert_equal [@account.id, @shared_with_user_account.id].sort, shared_to_account_ids_of("New Account")
  end

  test "onboarding account answers not found for an account the user cannot access and creates nothing" do
    assert_no_difference(["Account.count", "UsersAccount.count", "SharedAccount.count"]) do
      assert_raises(ActiveRecord::RecordNotFound) do
        post onboarding_account_accounts_path, params: new_account_params([@account.id, @outside_account.id]), headers: { "Accept" => "text/vnd.turbo-stream.html" }
      end
    end
  end

  test "a guest gets not found for the rename, delete and add member forms of a shared account" do
    manage_form_paths(@shared_with_user_account).each do |path|
      sign_in @user

      assert_raises(ActiveRecord::RecordNotFound, path) { get path }
    end
  end

  test "a guest cannot rename a shared account" do
    assert_raises(ActiveRecord::RecordNotFound) do
      patch account_path(@shared_with_user_account), params: { account: { name: "Renamed" } }
    end

    assert_equal "Shared With User Account", @shared_with_user_account.reload.name
  end

  test "a guest cannot delete a shared account" do
    assert_raises(ActiveRecord::RecordNotFound) { delete account_path(@shared_with_user_account) }

    assert_nil @shared_with_user_account.reload.deleted_at
  end

  test "a guest switches to a shared account" do
    post switch_accounts_path, params: { id: @shared_with_user_account.id }

    assert_response :redirect
    assert_equal @shared_with_user_account.id.to_s, cookies[:radar_current_account_id]
  end

  test "a member opens the rename, delete and add member forms of their account" do
    manage_form_paths(@account).each do |path|
      get path

      assert_response :ok, path
    end
  end

  test "a member renames their account" do
    patch account_path(@account), params: { account: { name: "Renamed" } }

    assert_response :redirect
    assert_equal "Renamed", @account.reload.name
  end

  test "a member deletes their account" do
    delete account_path(@account)

    assert_response :redirect
    assert_not_nil @account.reload.deleted_at
  end

  test "a former member of a deleted account cannot switch to an account shared with it" do
    delete account_path(@account)

    assert_raises(ActiveRecord::RecordNotFound) do
      post switch_accounts_path, params: { id: @shared_with_user_account.id }
    end
  end

  test "a former member of a deleted account no longer lists the pods of an account shared with it" do
    pod = clients(:pod1)
    pod.update!(account: @shared_with_user_account)
    cookies[:radar_current_account_id] = "-1"
    get clients_path(format: :json)
    assert_includes response.parsed_body.pluck("id"), pod.id

    delete account_path(@account)
    get clients_path(format: :json)

    assert_response :ok
    assert_not_includes response.parsed_body.pluck("id"), pod.id
  end

  test "a former member of a deleted account who had a shared account selected is sent away from its pods" do
    post switch_accounts_path, params: { id: @shared_with_user_account.id }
    delete account_path(@account)

    get clients_path(format: :json)

    assert_redirected_to "/dashboard"
    assert_not_equal @shared_with_user_account.id.to_s, cookies[:radar_current_account_id]
  end

  test "a deleted account that is still selected gives way to an account the user is a member of" do
    deleted_account = Account.create!(name: "Deleted Account", account_type: :organization)
    UsersAccount.create!(user: @user, account: deleted_account, joined_at: Time.now)
    delete account_path(deleted_account)
    cookies[:radar_current_account_id] = deleted_account.id.to_s

    get users_account_index_path

    assert_response :ok
    assert_equal @account.id.to_s, cookies[:radar_current_account_id]
    assert_not_includes response.body, "Deleted Account"
  end

  test "a former member of a deleted account with no account selected lands on the empty state" do
    delete account_path(@account)
    cookies.delete(:radar_current_account_id)

    get dashboard_path

    assert_response :ok
    assert_select "h3", "Let's set up your account"
  end

  test "the accounts menu lists the user's accounts with their options and shared accounts as shared" do
    get users_account_index_path

    assert_response :ok
    assert_select "[id=?]", "sidebar--account-container@#{@account.id}"
    assert_select "[id=?]", "sidebar--account-item-options-icon@#{@account.id}"
    assert_select "[id=?]", "sidebar--account-container-shared@#{@shared_with_user_account.id}"
    assert_select "[id=?]", "sidebar--account-container@#{@shared_with_user_account.id}", count: 0
  end

  test "a super user opens the rename, delete and add member forms of an account they are not a member of" do
    sign_in users(:superuser1)

    manage_form_paths(@shared_with_user_account).each do |path|
      get path

      assert_response :ok, path
    end
  end

  test "a super user renames and deletes an account they are not a member of" do
    sign_in users(:superuser1)

    patch account_path(@shared_with_user_account), params: { account: { name: "Renamed" } }
    delete account_path(@shared_with_user_account)

    @shared_with_user_account.reload
    assert_equal "Renamed", @shared_with_user_account.name
    assert_not_nil @shared_with_user_account.deleted_at
  end

  private

  def manage_form_paths(account)
    [edit_account_path(account), delete_account_path(account), add_member_account_path(account)]
  end

  def new_account_params(shared_to_accounts_ids)
    { account: { name: "New Account", account_type: "organization" }, shared_to_accounts_ids: shared_to_accounts_ids.to_json }
  end

  def shared_to_account_ids_of(name)
    account = Account.find_by!(name: name)
    SharedAccount.where(original_account_id: account.id).pluck(:shared_to_account_id).sort
  end
end
