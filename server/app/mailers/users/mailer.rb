class Users::Mailer < Devise::Mailer
  def account_exists(record, opts = {})
    devise_mail(record, :account_exists, opts)
  end

  def email_change_attempt(record, opts = {})
    devise_mail(record, :email_change_attempt, opts)
  end
end
