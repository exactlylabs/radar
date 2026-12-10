class NotificationsChannel < ApplicationCable::Channel
  # Called when the consumer has successfully
  # become a subscriber to this channel.
  def subscribed
    return reject unless current_user
    stream_for current_user.email
  end
end