class SharedUsersAccountController < ApplicationController
  before_action :authenticate_user!

  def delegate_access
    share_to_ids = params[:share_to].present? ? [*params[:share_to]] : []
    new_selected_ids = policy_scope(Account).find(share_to_ids).map(&:id)

    current_shared_accounts = policy_scope(SharedAccount).where(original_account_id: current_account.id)
    current_shared_to_account_ids = current_shared_accounts.pluck(:shared_to_account_id)

    # find new ids to add (prevent adding dups)
    account_ids_to_add = new_selected_ids - current_shared_to_account_ids

    # find ids which are no longer present (deleted)
    account_ids_to_delete = current_shared_to_account_ids - new_selected_ids
  
    # Add all new ones
    SharedAccount.transaction do
      account_ids_to_add.each do |id|
        new_shared_account = SharedAccount.new
        new_shared_account.original_account_id = current_account.id
        new_shared_account.shared_to_account_id = id
        new_shared_account.shared_at = Time.now
        new_shared_account.save!
      end
      current_shared_accounts.where(shared_to_account_id: account_ids_to_delete).destroy_all
    end

    respond_to do |format|
      format.html { redirect_back fallback_location: root_path, notice: "Account sharing updated successfully." }
    end
  end

  private
  def set_origin_account
    @origin_account = current_account if current_account.present?
  end
end