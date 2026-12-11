class InvitesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_invite, only: [:accept, :decline]
  before_action :require_managed_current_account, only: :invite_modal, unless: -> { current_account.is_all_accounts? }

  def create
    invite = params[:invite]
    if invite[:first_name].blank? || invite[:last_name].blank? || invite[:email].blank?
      respond_to do |format|
        format.html { redirect_back fallback_location: root_path, status: :unprocessable_entity, notice: "Error processing new invite request. Please try again." }
      end
      return # Required to stop method execution from proceeding
    end

    # Need to check if there is already an invite created for this
    # account with the given email and prevent dups as well as already
    # registered users in the account (invite was used)
    account_to_use = managed_accounts.find(invite[:account_id].presence || current_account.id)

    duplicate_invite_error = false
    already_created_invite = Invite.find_by(email: invite[:email], account: account_to_use)
    already_added_user = UsersAccount.joins(:user).where(user: { email: invite[:email] }, account: account_to_use)
    if already_created_invite.present? || already_added_user.present?
      duplicate_invite_error = true
    end

    if !duplicate_invite_error
      @new_invite = Invite.new invite_params
      @new_invite.account = account_to_use
      @new_invite.sent_at = Time.now
      secret = SecretsHelper.create_secret(16)
      @new_invite.token = secret
    end
    respond_to do |format|
      if !duplicate_invite_error && @new_invite.save
        token = "#{@new_invite.id}#{secret}"
        NotificationsChannel.broadcast_to("#{CHANNELS[:notifications]}_channel_#{@new_invite.email}", {type: "new_invite", account_name: @new_invite.account.name, account_id: @new_invite.account.id, invite_id: @new_invite.id})
        InviteMailer.with(invite: @new_invite, account: account_to_use, token: token).invite_email.deliver_later
        @notice = "Invite was successfully created."
        format.turbo_stream
        format.html { redirect_back fallback_location: root_path, notice: @notice }
      else
        @notice = duplicate_invite_error ? "Error: There is already an Invite with the given email!" : "There has been an error creating the Invite! Please try again later."
        format.turbo_stream { render status: :unprocessable_entity }
        format.html { redirect_back fallback_location: root_path, status: :unprocessable_entity, notice: @notice }
      end
    end
  end

  def invite_modal
  end

  def resend
    invite = policy_scope(Invite).where(account: managed_accounts).find(params[:id])
    secret = SecretsHelper.create_secret(16)
    respond_to do |format|
      if invite.update(token: secret, sent_at: Time.now)
        token = "#{invite.id}#{secret}"
        InviteMailer.with(invite: invite, account: invite.account, token: token).invite_email.deliver_later
        format.html { redirect_back fallback_location: root_path, notice: "Invite email was successfully re-sent." }
      else
        format.html { redirect_back fallback_location: root_path, notice: "Error resending invite!" }
      end
    end
  end

  def accept
    @invite_id = @invite.id
    invite_account_name = @invite.account.name
    @user_account = UsersAccount.create!(user_id: current_user.id, account_id: @invite[:account_id], joined_at: Time.now, invited_at: @invite[:sent_at])
    @invite.destroy!
    @notice = "You are now part of #{invite_account_name}. Refresh to see changes..."
  end

  def decline
    @invite_id = @invite.id
    @invite.destroy!
    @notice = "Invitation to #{@invite.account.name} declined successfully."
  end

  def pending_invites_panel
  end

  private
  def invite_params
    params.require(:invite).permit(:first_name, :last_name, :email, :account_id)
  end

  def set_invite
    @invite = Invite.where(email: current_user.email).find(params[:id])
  end
end
