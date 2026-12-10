class Users::ConfirmationsController < Devise::ConfirmationsController
  include UnconfirmedUserSession
  helper_method :unconfirmed_user

  def create
    user = unconfirmed_user
    if user.nil?
      redirect_to new_user_session_path, notice: "Log in to get a new link."
    else
      user.send_confirmation_instructions
      redirect_to new_user_confirmation_path, notice: "We sent you a new link."
    end
  end
end
