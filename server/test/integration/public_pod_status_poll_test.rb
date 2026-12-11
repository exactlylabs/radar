require "test_helper"

class PublicPodStatusPollTest < ActionDispatch::IntegrationTest
  TURBO_STREAM = { "Accept" => "text/vnd.turbo-stream.html" }

  test "a poll that shows the pod's current status and measurement gets no content" do
    get "/update_public_page/pod1", params: { key: shown_key }, headers: TURBO_STREAM

    assert_response :no_content
    assert_empty response.body
  end

  test "a poll that shows an old status gets the page with the new one" do
    key = shown_key
    clients(:pod1).update!(online: true)

    get "/update_public_page/pod1", params: { key: key }, headers: TURBO_STREAM

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action=update][target=public-page-pod1] .public--pod-desktop-container [data-pod-status=Online]"
  end

  test "a poll that shows an old measurement gets the page with the new one" do
    pod = clients(:pod1)
    pod.update!(online: true)
    key = shown_key
    Measurement.create!(client: pod, account_id: pod.account_id, download: 123.456, upload: 45.678)

    get "/update_public_page/pod1", params: { key: key }, headers: TURBO_STREAM

    assert_response :success
    assert_select "turbo-stream[action=update][target=public-page-pod1] .public--pod-desktop-container .public--speed-text", text: /123.46 Mbps/
  end

  private

  def shown_key
    get "/update_public_page/pod1", headers: TURBO_STREAM
    css_select("data[data-public-pod-status-target=key]").first["value"]
  end
end

class PublicPodStatusPageTest < ActionView::TestCase
  include Devise::Test::ControllerHelpers

  test "the public pod page shows the status and the latest measurement its poll sends" do
    @client = clients(:pod1)
    Measurement.create!(client: @client, account_id: @client.account_id, download: 10, upload: 5,
                        created_at: Time.utc(2026, 12, 1, 12, 30, 45, 123456))

    render template: "public_pod/status"

    assert_select "turbo-frame#public-page-pod1[data-controller=public-pod-status] data[data-public-pod-status-target=key][value=?]", "Offline/2026-12-01T12:30:45.123456Z"
  end
end
