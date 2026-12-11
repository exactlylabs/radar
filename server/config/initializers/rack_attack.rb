require Rails.root.join("lib/request_limit_counters").to_s

Rack::Attack.cache.store = RequestLimitCounters.new(
  url: ENV["REDIS_URL"] || "redis://localhost:6379",
  connections: Integer(ENV.fetch("RAILS_MAX_THREADS", 5))
)

refused_page = File.read(Rails.public_path.join("429.html"))

Rack::Attack.throttled_responder = lambda do |req|
  match = req.env["rack.attack.match_data"]
  retry_after = match[:period] - (match[:epoch_time] % match[:period])
  minutes = (retry_after / 60.0).ceil
  wait = "#{minutes} #{"minute".pluralize(minutes)}"
  message = "Too many requests. Please wait #{wait} and try again."

  refusal = [429, { "Content-Type" => "application/json", "Retry-After" => retry_after.to_s }, [{ error: message }.to_json]]

  if req.path.start_with?("/client_api/")
    ClientApi::V1::ApiController.action(:too_many_requests).call(req.env.merge("request_limits.refusal" => refusal))
  elsif (frame = req.get_header("HTTP_TURBO_FRAME"))
    frame_with_message = %(<turbo-frame id="#{ERB::Util.html_escape(frame)}" autoscroll><div class="devise--alert mb-8" data-alert-type="alert">#{message}</div></turbo-frame>)
    [429, { "Content-Type" => "text/html; charset=utf-8", "Retry-After" => retry_after.to_s }, [frame_with_message]]
  elsif req.get_header("HTTP_ACCEPT").to_s.include?("text/html")
    [429, { "Content-Type" => "text/html; charset=utf-8", "Retry-After" => retry_after.to_s }, [refused_page.sub("{{wait}}", wait)]]
  else
    refusal
  end
end

public_test_pod = ->(req) { ActionDispatch::Journey::Router::Utils.unescape_uri(req.path.split("/")[2]) }
pod_id_shape = /\A[a-zA-Z0-9]+\z/

request_kind = lambda do |req|
  method = req.head? ? "GET" : req.request_method
  path_without_format = req.path.sub(%r{\.[^/.]+\z}, "")

  case [method, path_without_format]
  in ["POST", "/users/sign_in" | "/users/sign_in_from_invite"] |
     ["GET", "/users/invite_sign_in" | "/users/invite_sign_up" | "/users/confirmation" | "/users/unlock"] |
     ["PUT" | "PATCH", "/users/password"] |
     ["PUT", "/users/edit_password"]
    "secret-checks"
  in ["PUT" | "PATCH", "/users"] | ["PUT", "/users/edit_email"]
    "email-changes"
  in ["POST", "/users" | "/users/register" | "/users/register_from_invite"]
    "sign-ups"
  in ["POST", "/users/password" | "/users/confirmation" | "/users/unlock"]
    "account-emails"
  in ["POST", "/invites" | "/invites/resend"]
    "invites"
  in ["POST", "/mobile_api/v1/authenticate/new_code"]
    "mobile-codes"
  in ["POST", "/mobile_api/v1/authenticate/get_token"]
    "mobile-code-tries"
  in ["GET", %r{\A/client_api/v1/tiles/}]
    "map-tiles"
  in ["POST", "/client_api/v1/geocode" | "/client_api/v1/suggestions" | "/client_api/v1/coordinates" | "/geocode" | "/reverse_geocode" | "/suggestions"] |
     ["GET", "/client_api/v1/user_coordinates"]
    "address-lookups"
  in ["OPTIONS", _] | [_, "/client_api/v1/ws"]
    nil
  in [_, %r{\A/client_api/v1/}]
    "widget-api"
  in ["POST", "/api/v1/clients" | "/clients" | "/pods"]
    "pod-registrations"
  in ["POST", "/get_started_modal_step_1_submit" | "/get_started_modal_step_2_submit"]
    "get-started-forms"
  in ["POST", %r{\A/(clients|pods)/[^/]+/run_public_test\z}]
    pod = public_test_pod.call(req)
    pod.valid_encoding? && pod.match?(pod_id_shape) && Client.exists?(unix_user: pod) ? "public-tests" : "unknown-pod-tests"
  else
    nil
  end
end

request_keys = {
  address: lambda do |req|
    address = IPAddr.new(req.ip).native
    address.ipv6? ? address.mask(64).to_s : address.to_s
  end,
  pod: public_test_pod
}

{
  "secret-checks" => { address: [400, 5.minutes] },
  "email-changes" => { address: [50, 1.hour] },
  "sign-ups" => { address: [300, 1.hour] },
  "account-emails" => { address: [200, 1.hour] },
  "invites" => { address: [200, 1.hour] },
  "mobile-codes" => { address: [300, 1.hour] },
  "mobile-code-tries" => { address: [1000, 1.hour] },
  "map-tiles" => { address: [5000, 10.seconds] },
  "address-lookups" => { address: [3000, 5.minutes] },
  "widget-api" => { address: [2000, 5.minutes] },
  "pod-registrations" => { address: [300, 1.hour] },
  "get-started-forms" => { address: [300, 10.minutes] },
  "public-tests" => { pod: [6, 1.hour] },
  "unknown-pod-tests" => { address: [60, 1.hour] },
}.each do |kind, limits|
  limits.each do |key, (limit, period)|
    Rack::Attack.throttle("#{kind}/#{key}", limit: limit, period: period) do |req|
      req_kind = req.env.fetch("request_limits.kind") { |name| req.env[name] = request_kind.call(req) }
      request_keys.fetch(key).call(req) if req_kind == kind
    end
  end
end

ActiveSupport::Notifications.subscribe("throttle.rack_attack") do |*, payload|
  req = payload[:request]
  rule = req.env["rack.attack.matched"]
  key = req.env["rack.attack.match_discriminator"]
  match = req.env["rack.attack.match_data"]
  Rails.logger.warn("Request limit reached: rule=#{rule} key=#{key} #{req.request_method} #{req.path}")
  next unless match[:count] == match[:limit] + 1

  if rule.end_with?("/address")
    address = IPAddr.new(key)
    prefix = address.ipv4? ? 24 : 48
    key = "#{address.mask(prefix)}/#{prefix}"
  end
  next unless Rack::Attack.cache.count("reported/#{rule}:#{key}", 1.hour) == 1

  window = ActiveSupport::Duration.build(match[:period]).inspect
  RequestLimitReports.capture("Request limit reached: #{rule}, #{match[:limit]} per #{window}", level: :warning, tags: { request_limit_key: key })
end
