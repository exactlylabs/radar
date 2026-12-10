module UnconfirmedUserSession
  def remember_unconfirmed_user(user)
    session[:unconfirmed_user_id] = user.id
  end

  def unconfirmed_user
    user = User.find_by(id: session[:unconfirmed_user_id])
    user unless user&.confirmed?
  end
end
