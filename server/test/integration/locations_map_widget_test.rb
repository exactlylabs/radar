require "test_helper"

class LocationsMapWidgetTest < ActionDispatch::IntegrationTest
  include RangeEvaluator

  setup do
    UsersAccount.create!(user: users(:user1), account: accounts(:root), joined_at: Time.current, invited_at: Time.current)
    sign_in_as users(:user1)
    @location = locations(:online1)
    @pod = clients(:pod1)
    @pod.update!(location: @location)
  end

  test "a network's row shows the mean download of its pod's tests and the change from the previous period" do
    previous_start, current_start, = get_current_and_previous_period(LAST_7_DAYS)
    3.times do |hour|
      add_hourly_tests((previous_start + 1.day).beginning_of_hour + hour.hours, ndt7: 400, ookla: 600)
      add_hourly_tests((current_start + 1.day).beginning_of_hour + hour.hours, ndt7: 600, ookla: 900)
    end
    RefreshAggregatedMeasurementsJob.rebuild_all!

    get search_locations_path(days: LAST_7_DAYS, format: :turbo_stream)

    assert_response :success
    row = assert_select("[data-location-id=?]", @location.id.to_s, count: 1).first
    shown = row.at_css(".widgets--location-avg-container .help-dark-text").text
    assert_equal ["750.0 Mbps", "750.0", "50.0%"], [shown, row["data-location-download"], row["data-location-download-diff"]]
  end

  test "a network's row carries the mean upload of its pod's tests and the change from the previous period" do
    previous_start, current_start, = get_current_and_previous_period(LAST_7_DAYS)
    3.times do |hour|
      add_hourly_tests((previous_start + 1.day).beginning_of_hour + hour.hours, ndt7: 400, ookla: 600)
      add_hourly_tests((current_start + 1.day).beginning_of_hour + hour.hours, ndt7: 600, ookla: 1200)
    end
    RefreshAggregatedMeasurementsJob.rebuild_all!

    get search_locations_path(days: LAST_7_DAYS, format: :turbo_stream)

    assert_response :success
    row = assert_select("[data-location-id=?]", @location.id.to_s, count: 1).first
    assert_equal ["90.0", "80.0%"], [row["data-location-upload"], row["data-location-upload-diff"]]
  end

  test "a test just after a period's start counts in that period, in any time zone" do
    travel_to Time.utc(2026, 12, 10, 14, 37) do
      add_test(Time.utc(2026, 12, 8, 14, 42), download: 200)
      add_test(Time.utc(2026, 12, 9, 14, 42), download: 1000)
      add_test(Time.utc(2026, 12, 9, 17, 42), download: 100)
      RefreshAggregatedMeasurementsJob.rebuild_all!

      ["UTC", "Asia/Kolkata"].each do |zone|
        cookies[:timezone] = zone
        get search_locations_path(days: LAST_24_HOURS, format: :turbo_stream)

        assert_response :success
        row = assert_select("[data-location-id=?]", @location.id.to_s, count: 1).first
        shown = row.at_css(".widgets--location-avg-container .help-dark-text").text
        assert_equal ["550.0 Mbps", "550.0", "175.0%"], [shown, row["data-location-download"], row["data-location-download-diff"]], zone
      end
    end
  end

  private

  def add_hourly_tests(hour, ndt7:, ookla:)
    add_test(hour + 5.minutes, download: ndt7, style: "NDT7")
    add_test(hour + 35.minutes, download: ookla, style: "OOKLA")
  end

  def add_test(at, download:, style: "NDT7")
    Measurement.insert_all!([{
      client_id: @pod.id, location_id: @location.id, account_id: @location.account_id, style: style,
      download: download, upload: download / 10.0, latency: 10,
      processed_at: at, created_at: at, updated_at: at,
    }])
  end
end
