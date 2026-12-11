require "test_helper"

class MobileAccountSettingsApiTest < ActionDispatch::IntegrationTest
  test "when patch settings sent with lon/lat, expect just home_lonlat updated" do
    m_user = mobile_user_device("test@test.com")
    mobile_patch(m_user, "/mobile_api/v1/user/settings", params: {home_latitude: 47, home_longitude: -122})

    assert_response :success

    assert_not_nil m_user.user.mobile_account_settings.home_lonlat
    assert_equal 47, m_user.user.mobile_account_settings.home_lonlat.latitude
    assert_equal -122, m_user.user.mobile_account_settings.home_lonlat.longitude
    assert_nil m_user.user.mobile_account_settings.mobile_monthly_cost
    assert_nil m_user.user.mobile_account_settings.fixed_expected_download
    assert_nil m_user.user.mobile_account_settings.fixed_expected_upload
    assert_nil m_user.user.mobile_account_settings.fixed_monthly_cost
  end

  test "when patch with all settings, expect data updated" do
    m_user = mobile_user_device("test@test.com")
    mobile_patch(m_user, "/mobile_api/v1/user/settings", params: {
      home_latitude: 23.4, home_longitude: 11.9,
      mobile_monthly_cost: 14.4,
      fixed_expected_download: 500.0,
      fixed_expected_upload: 300.0,
      fixed_monthly_cost: 49.99,
    })

    assert_response :success
    assert_equal 23.4, m_user.user.mobile_account_settings.home_lonlat.latitude
    assert_equal 11.9, m_user.user.mobile_account_settings.home_lonlat.longitude
    assert_equal 14.4, m_user.user.mobile_account_settings.mobile_monthly_cost
    assert_equal 500.0, m_user.user.mobile_account_settings.fixed_expected_download
    assert_equal 300.0, m_user.user.mobile_account_settings.fixed_expected_upload
    assert_equal 49.99, m_user.user.mobile_account_settings.fixed_monthly_cost
  end

  test "when get user settings, expect response" do
    m_user = mobile_user_device("test@test.com")
    m_user.user.mobile_account_settings.update(
      home_lonlat: 'POINT(11.9 23.4)',
      mobile_monthly_cost: 14.4,
      fixed_expected_download: 500.0,
      fixed_expected_upload: 300.0,
      fixed_monthly_cost: 49.99,
    )

    mobile_get(m_user, "/mobile_api/v1/user/settings")

    assert_response :success
    assert_equal({
      "home_latitude" => 23.4,
      "home_longitude" => 11.9,
      "mobile_monthly_cost" => 14.4,
      "fixed_expected_download" => 500.0,
      "fixed_expected_upload" => 300.0,
      "fixed_monthly_cost" => 49.99,
    }, @response.parsed_body)
  end
end
