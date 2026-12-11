class UpdateGroupPolicy < ApplicationPolicy
  class Scope < Scope
    def resolve
      if UpdateGroupPolicy.new(@auth_holder, scope).manage?
        UpdateGroup.all
      else
        scope.none
      end
    end
  end

  def manage?
    @auth_holder.present? && @auth_holder.user.super_user && !@auth_holder.is_super_user_disabled?
  end
end
