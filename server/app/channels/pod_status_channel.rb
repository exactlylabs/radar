class PodStatusChannel < ApplicationCable::Channel
  # Called when the consumer has successfully
  # become a subscriber to this channel.
  def subscribed
    return reject unless current_user
    if current_user.super_user?
      stream_for :all_pods
    else
      AccountPolicy::Scope.new(AuthenticationHolder.new(current_user), Account).resolve.each { |account| stream_for account }
    end
  end

  def self.broadcast_status(client)
    status = client.slice(:id, :name, :online, :test_requested)
    broadcast_to(:all_pods, status)
    broadcast_to(client.account, status) if client.account
  end
end
