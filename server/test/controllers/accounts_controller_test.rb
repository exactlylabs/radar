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

  private

  def new_account_params(shared_to_accounts_ids)
    { account: { name: "New Account", account_type: "organization" }, shared_to_accounts_ids: shared_to_accounts_ids.to_json }
  end

  def shared_to_account_ids_of(name)
    account = Account.find_by!(name: name)
    SharedAccount.where(original_account_id: account.id).pluck(:shared_to_account_id).sort
  end
end
