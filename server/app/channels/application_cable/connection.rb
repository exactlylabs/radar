module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_user, :client
    rescue_from StandardError, with: :report_error

    def allow_request_origin?
      pod_request? || super
    end

    def connect
      if pod_request?
        self.client = authenticated_pod
        on_client_connected
      else
        self.current_user = logged_in_user
      end
    end

    def disconnect
      if self.client.present?
        on_client_disconnected
      end
    end

    private

    def pod_request?
      request.user_agent.to_s.start_with?("RadarPods")
    end

    # Devise hooks throw :warden for a session user who may no longer log in, such as a locked one.
    def logged_in_user
      catch(:warden) do
        user = env["warden"].user
        return user if user
      end
      reject_unauthorized_connection
    end

    def report_error(error)
      Sentry.capture_exception(error)
    end

    def authenticated_pod
      credential = request.authorization&.match(/\ABasic (?<unix_user>[^:]+):(?<secret>.+)\z/)
      reject_unauthorized_connection unless credential
      Client.find_by_unix_user(credential[:unix_user])&.authenticate_secret(credential[:secret]) || reject_unauthorized_connection
    end

    def on_client_connected
      if request.user_agent.starts_with? "RadarPodsAgent"
        if request.headers["Sec-Radar-Service-Started"] == "true"
          self.client.record_event(Client::Events::SERVICE_STARTED, {}, Time.now)
        end
        self.client.ip = request.remote_ip
        self.client.pinged_at = Time.now
        self.client.save!
        self.client.connected!
      end
    end

    def on_client_disconnected
      if request.user_agent.starts_with? "RadarPodsAgent"
        self.client.disconnected!
      end
    end
  end
end
