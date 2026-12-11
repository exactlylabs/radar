class ClientPolicy < ApplicationPolicy
  class Scope < Scope
    def resolve
      if @auth_holder&.user&.super_user? && !@auth_holder.is_super_user_disabled?
        scope.all
      elsif @auth_holder&.is_all_accounts?
        user = @auth_holder.user
        all_pods = []
        user.accounts.not_deleted.each do |account|
          all_pods.append(*account.clients.pluck(:id))
        end
        user.shared_accounts.each do |account|
          all_pods.append(*account.clients.pluck(:id))
        end
        scope.where(id: all_pods)
      else
        super
      end
    end
  end

  class ClaimableScope < Scope
    EXACTLY_STAGING_ACCOUNT_ID = 96

    def resolve
      accounts = AccountPolicy::Scope.new(@auth_holder, Account).resolve
      scope.where(account_id: nil, claimed_by_id: nil)
           .or(scope.where(account_id: accounts.select(:id)))
           .or(scope.where(account_id: EXACTLY_STAGING_ACCOUNT_ID))
    end
  end

  def superaccount_or_in_scope?
    scope = Scope.new(@auth_holder, Client)
    @auth_holder&.account.superaccount? || scope.resolve.where(id: @record.id).exists?
  end

end
