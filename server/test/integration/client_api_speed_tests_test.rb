require 'test_helper'

class ClientApiSpeedTestsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  NEW_CONTACT = {
    client_email: "new@example.com",
    client_phone: "555-0199",
    client_first_name: "New",
    client_last_name: "Name"
  }.freeze

  setup do
    Geocoder::Lookup::Test.set_default_stub([])
  end

  test "create answers only the id and the contact token" do
    speed_test = create_speed_test

    assert_equal ["contact_token", "id"], speed_test.keys.sort
  end

  test "contact update with the token from create saves the contact info and answers only the id" do
    speed_test = create_speed_test

    put "/client_api/v1/speed_tests/#{speed_test["id"]}", params: NEW_CONTACT.merge(contact_token: speed_test["contact_token"]), as: :json

    assert_response :ok
    assert_equal({ "id" => speed_test["id"] }, @response.parsed_body)
    saved = ClientSpeedTest.find(speed_test["id"])
    assert_equal ["new@example.com", "555-0199", "New", "Name"], [saved.client_email, saved.client_phone, saved.client_first_name, saved.client_last_name]
  end

  test "contact update without a token answers not found and keeps the contact info" do
    speed_test = create_speed_test

    put "/client_api/v1/speed_tests/#{speed_test["id"]}", params: NEW_CONTACT, as: :json

    assert_response :not_found
    assert_equal "ann@example.com", ClientSpeedTest.find(speed_test["id"]).client_email
  end

  test "contact update with a wrong token answers not found and keeps the contact info" do
    speed_test = create_speed_test

    put "/client_api/v1/speed_tests/#{speed_test["id"]}", params: NEW_CONTACT.merge(contact_token: "wrong"), as: :json

    assert_response :not_found
    assert_equal "ann@example.com", ClientSpeedTest.find(speed_test["id"]).client_email
  end

  test "contact update with a token that is not text answers not found and keeps the contact info" do
    speed_test = create_speed_test

    put "/client_api/v1/speed_tests/#{speed_test["id"]}", params: NEW_CONTACT.merge(contact_token: 123), as: :json

    assert_response :not_found
    assert_equal "ann@example.com", ClientSpeedTest.find(speed_test["id"]).client_email
  end

  test "contact update with the token of another speed test answers not found and keeps the contact info" do
    speed_test = create_speed_test
    other_speed_test = create_speed_test

    put "/client_api/v1/speed_tests/#{speed_test["id"]}", params: NEW_CONTACT.merge(contact_token: other_speed_test["contact_token"]), as: :json

    assert_response :not_found
    assert_equal "ann@example.com", ClientSpeedTest.find(speed_test["id"]).client_email
    assert_equal "ann@example.com", ClientSpeedTest.find(other_speed_test["id"]).client_email
  end

  test "speed test list is not routed" do
    create_speed_test

    assert_raises(ActionController::RoutingError) do
      get "/client_api/v1/speed_tests?client_id=#{widget_clients(:widgetClient1).id}"
    end
  end

  private

  def create_speed_test
    post "/client_api/v1/speed_tests?client_id=#{widget_clients(:widgetClient1).id}", params: {
      result: { raw: [] },
      speed_test: {
        latitude: 30.0,
        longitude: -120.0,
        tested_at: Time.current.iso8601,
        address: "1 Main St",
        street: "Main St",
        house_number: "1",
        postal_code: "12345",
        client_first_name: "Ann",
        client_last_name: "Lee",
        client_email: "ann@example.com",
        client_phone: "555-0100"
      }
    }, as: :json
    assert_response :created
    @response.parsed_body
  end
end
