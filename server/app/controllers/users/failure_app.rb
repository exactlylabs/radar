class Users::FailureApp < Devise::FailureApp
  include EmailToConfirmSession

  def respond
    user = warden.winning_strategy&.user
    remember_email_to_confirm(user.email) if warden_message == :unconfirmed && user
    super
  end

  protected

  def route(scope)
    warden_message == :unconfirmed ? :"new_#{scope}_confirmation_url" : super
  end
end
