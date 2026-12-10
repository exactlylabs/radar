class WatchdogPubChannel < ApplicationCable::Channel
  # Channel dedicated to provide info on watchdog updates, without exposing the commands part

  def subscribed
    return reject unless current_user
    auth_holder = AuthenticationHolder.new(current_user).tap(&:set_all_accounts)
    @client = ClientPolicy::Scope.new(auth_holder, Client).resolve.find_by(id: params[:id])
    return reject unless @client
    stream_for @client
  end

  def receive(data)
    if data["action"] == "scan_wifi"
      WatchdogChannel.broadcast_wireless_scan_requested(@client)
    end
  end

  def scan_wifi(data)
    WatchdogChannel.broadcast_wireless_scan_requested(@client)
  end
end
