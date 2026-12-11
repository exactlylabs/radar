class AddSumsAndCountsToAggregatedMeasurements < ActiveRecord::Migration[6.1]
  TABLES = %i[
    aggregated_measurements_by_hours
    aggregated_measurements_by_days
    aggregated_pod_measurements_by_hours
    aggregated_pod_measurements_by_days
  ].freeze

  def change
    TABLES.each do |table|
      add_column table, :download_sum, :float
      add_column table, :upload_sum, :float
      add_column table, :measurements_count, :bigint
    end
  end
end
