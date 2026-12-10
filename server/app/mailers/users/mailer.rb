class Users::Mailer < Devise::Mailer
  def account_exists(record, opts = {})
    devise_mail(record, :account_exists, opts)
  end
end
