module EmailToConfirmSession
  def remember_email_to_confirm(email)
    session[:email_to_confirm] = email
  end

  def email_to_confirm
    session[:email_to_confirm]
  end
end
