class AllAccountsAccount
  attr_reader :id

  def initialize
    @id = -1
  end

  def name
    "All accounts"
  end

  def superaccount
    false
  end

  def superaccount?
    superaccount
  end

  def is_all_accounts?
    true
  end

  def get_share_state_string(scoped_shared_users_accounts)
    "N/A"
  end
end
