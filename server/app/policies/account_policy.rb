class AccountPolicy < ApplicationPolicy
  class Scope < Scope
    def resolve
      if @auth_holder.present?
        user = @auth_holder.user
        if user.super_user? && !@auth_holder.is_super_user_disabled?
          scope.all.not_deleted
        else
          scope.where(id: user.member_accounts).or(scope.where(id: user.shared_accounts))
        end
      else
        scope.none
      end
    end
  end

  class ScopeWithoutShared < Scope
    def resolve
      if @auth_holder.present?
        user = @auth_holder.user
        if user.super_user? && !@auth_holder.is_super_user_disabled?
          scope.all.not_deleted
        else
          scope.where(id: user.member_accounts)
        end
      else
        scope.none
      end
    end
  end
end
