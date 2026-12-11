class FillSumsAndCountsOfAggregatedMeasurements < ActiveRecord::Migration[6.1]
  TABLES = %i[
    aggregated_measurements_by_hours
    aggregated_measurements_by_days
    aggregated_pod_measurements_by_hours
    aggregated_pod_measurements_by_days
  ].freeze
  COLUMNS = %i[download_sum upload_sum measurements_count].freeze

  def up
    RefreshAggregatedMeasurementsJob.rebuild_all!
    change_columns_null(false)
  end

  def down
    change_columns_null(true)
  end

  private

  def change_columns_null(null)
    TABLES.each do |table|
      change_table(table, bulk: true) do |t|
        COLUMNS.each { |column| t.change_null(column, null) }
      end
    end
  end
end
