class Users::FailureApp < Devise::FailureApp
  protected

  def route(scope)
    warden_message == :unconfirmed ? :"new_#{scope}_confirmation_url" : super
  end
end
