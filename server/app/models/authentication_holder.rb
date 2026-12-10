class AuthenticationHolder
  attr_reader :user, :account

  def initialize(user, is_all_accounts=false, is_shared_account=false, super_user_disabled=false)
    @user, @is_all_accounts, @is_shared_account, @super_user_disabled = user, is_all_accounts, is_shared_account, super_user_disabled
  end

  def is_super_user_disabled?
    @super_user_disabled
  end

  def is_all_accounts?
    @is_all_accounts
  end

  def is_shared_account?
    @is_shared_account
  end

  def set_all_accounts
    @is_all_accounts = true
    @account = AllAccountsAccount.new
    unset_shared_account
  end

  def unset_all_accounts
    @is_all_accounts = false
  end

  def set_shared_account
    @is_shared_account = true
    unset_all_accounts
  end

  def unset_shared_account
    @is_shared_account = false
  end

  def set_user(user)
    @user = user
  end

  def set_account(account)
    @account = account
  end

  def set_super_user_disabled(value)
    @super_user_disabled = value
  end
end
