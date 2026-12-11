module PublicPodHelper
  def public_page_key(client)
    "#{client.status}/#{client.latest_measurement&.created_at&.utc&.iso8601(6)}"
  end
end
