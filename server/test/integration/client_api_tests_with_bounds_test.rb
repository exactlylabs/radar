require 'test_helper'

class ClientApiTestsWithBoundsTest < ActionDispatch::IntegrationTest
  setup do
    Geocoder::Lookup::Test.set_default_stub([])
  end

  test "a bound that is not a number answers bad request with a message" do
    get_tests_with_bounds(box.merge(sw_lat: "abc"))

    assert_response :bad_request
    assert response.parsed_body.key?("msg")
  end

  test "a missing bound answers bad request with a message" do
    get_tests_with_bounds(box.except(:ne_lng))

    assert_response :bad_request
    assert response.parsed_body.key?("msg")
  end

  test "answers each test with its location, speeds and provider name" do
    with_provider = speed_test(
      lng: -5.25, lat: 12.5, tested_at: Time.utc(2026, 3, 2),
      network_location: "home", network_type: "wifi", state: "Virginia", city: "Arlington", street: "Main St",
      download_avg: 105.5, upload_avg: 12.25, loss: 0.5, latency: 20.0, autonomous_system: autonomous_systems(:as_1)
    )
    without_provider = speed_test(lng: 3, lat: 18, tested_at: Time.utc(2026, 3, 1))

    get_tests_with_bounds(box)

    assert_response :ok
    assert_equal(
      %([{"id":#{with_provider.id},"latitude":12.5,"longitude":-5.25,"network_location":"home","network_type":"wifi",) +
      %("state":"Virginia","city":"Arlington","street":"Main St","download_avg":105.5,"upload_avg":12.25,"loss":0.5,) +
      %("latency":20.0,"autonomous_system":{"autonomous_system_org":{"name":"Test Org 1"}}},) +
      %({"id":#{without_provider.id},"latitude":18.0,"longitude":3.0,"network_location":null,"network_type":null,) +
      %("state":null,"city":null,"street":null,"download_avg":null,"upload_avg":null,"loss":null,) +
      %("latency":null,"autonomous_system":{"autonomous_system_org":{"name":null}}}]),
      response.body
    )
  end

  test "answers only the tests inside the box" do
    center = speed_test(lng: 0, lat: 15)
    near_south_edge = speed_test(lng: 0, lat: 10.05)
    speed_test(lng: 0, lat: 20.2)
    speed_test(lng: 40, lat: 40)

    get_tests_with_bounds(box)

    assert_response :ok
    assert_equal [center.id, near_south_edge.id].sort, response_ids.sort
  end

  test "answers the newest tests first, up to the number of dots" do
    oldest = speed_test(lng: 1, lat: 11, tested_at: Time.utc(2026, 1, 1))
    newest = speed_test(lng: 2, lat: 12, tested_at: Time.utc(2026, 1, 3))
    middle = speed_test(lng: 3, lat: 13, tested_at: Time.utc(2026, 1, 2))

    get_tests_with_bounds(box)
    assert_equal [newest.id, middle.id, oldest.id], response_ids

    get_tests_with_bounds(box.merge(dots: 2))
    assert_equal [newest.id, middle.id], response_ids
  end

  test "answers only the widget client's tests unless global" do
    client = WidgetClient.create!(client_name: "other", client_urls: [])
    own = speed_test(lng: 1, lat: 11, tested_by: client.id)
    others = speed_test(lng: 2, lat: 12, tested_by: widget_clients(:widgetClient1).id)

    get_tests_with_bounds(box.merge(client_id: client.id))
    assert_equal [own.id], response_ids

    get_tests_with_bounds(box.merge(client_id: client.id, global: true))
    assert_equal [own.id, others.id].sort, response_ids.sort

    get_tests_with_bounds(box.merge(global: true))
    assert_equal [own.id, others.id].sort, response_ids.sort

    get_tests_with_bounds(box.merge(client_id: widget_clients(:widgetClient1).id))
    assert_equal [own.id, others.id].sort, response_ids.sort
  end

  private

  def box
    { client_id: widget_clients(:widgetClient1).id, sw_lat: 10, sw_lng: -10, ne_lat: 20, ne_lng: 10 }
  end

  def get_tests_with_bounds(params)
    get "/client_api/v1/tests_with_bounds", params: params, headers: { "Accept" => "*/*" }
  end

  def speed_test(lng:, lat:, tested_at: Time.utc(2026, 1, 1), tested_by: widget_clients(:widgetClient1).id, **attributes)
    ClientSpeedTest.create!(lonlat: "POINT(#{lng} #{lat})", tested_at: tested_at, tested_by: tested_by, **attributes)
  end

  def response_ids
    response.parsed_body.map { |speed_test| speed_test["id"] }
  end
end
