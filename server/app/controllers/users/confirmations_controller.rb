class Users::ConfirmationsController < Devise::ConfirmationsController
  include EmailToConfirmSession
  helper_method :email_to_confirm

  def show
    super { |user| user.errors.delete(:email, :already_confirmed) if user.encrypted_password.blank? }
  end

  def create
    if email_to_confirm.nil?
      redirect_to new_user_session_path, notice: "Log in to get a new link."
    else
      User.find_by(email: email_to_confirm)&.send_sign_up_instructions
      redirect_to new_user_confirmation_path, notice: "We sent you a new link."
    end
  end

  protected

  def after_confirmation_path_for(resource_name, resource)
    token = resource.start_setting_password!
    token ? edit_user_password_path(reset_password_token: token) : super
  end
end
