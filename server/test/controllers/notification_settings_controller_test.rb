require "test_helper"

class NotificationSettingsControllerTest < ActionDispatch::IntegrationTest
  NOTIFICATION_OPTIONS = %w[
    email_notifications_enabled
    pod_loses_total_connectivity
    pod_recovers_total_connectivity
    pod_loses_partial_connectivity
    pod_recovers_partial_connectivity
    significant_speed_variation
    isp_goes_offline
    isp_comes_back_online
  ].freeze

  setup do
    UsersAccount.create!(user: users(:user1), account: accounts(:root), joined_at: Time.current, invited_at: Time.current)
    sign_in_as users(:user1)
  end

  test "every toggle on the notification settings page turns its option on" do
    get notification_settings_path
    toggles = css_select("input[data-action$='#toggleNotificationOption']").map { |input| input["id"] }

    assert_equal NOTIFICATION_OPTIONS.sort, toggles.sort
    toggles.each do |option|
      put toggle_notification_option_notification_settings_path, params: { option_id: option, is_enabled: "true", format: :turbo_stream }
      assert_response :success
    end
    settings = NotificationSettings.find_by!(user: users(:user1), account: accounts(:root))
    NOTIFICATION_OPTIONS.each { |option| assert settings[option], "#{option} is on" }
  end

  test "an option that is not a notification setting changes nothing" do
    get notification_settings_path

    assert_raises(ActionController::BadRequest) do
      put toggle_notification_option_notification_settings_path, params: { option_id: "account_id", is_enabled: accounts(:other).id, format: :turbo_stream }
    end
    assert_equal [accounts(:root).id], NotificationSettings.where(user: users(:user1)).pluck(:account_id)
  end
end
