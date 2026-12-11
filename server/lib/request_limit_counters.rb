require "connection_pool"
require "redis"
require_relative "request_limit_reports"

class RequestLimitCounters
  TIMEOUT_SECONDS = 0.25
  PAUSE_AFTER_FAILURE_SECONDS = 10
  FAILURE_REPORT_INTERVAL_SECONDS = 5 * 60

  def initialize(url:, connections:, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    @connections = ConnectionPool.new(size: connections) do
      Redis.new(url: url, connect_timeout: TIMEOUT_SECONDS, read_timeout: TIMEOUT_SECONDS, write_timeout: TIMEOUT_SECONDS, reconnect_attempts: 0)
    end
    @clock = clock
    @paused_until = 0
    @failure_reports = Mutex.new
    @next_failure_report_at = 0
  end

  def increment(key, amount, expires_in:)
    return 0 if @clock.call < @paused_until

    @connections.with do |redis|
      redis.pipelined do |pipeline|
        pipeline.incrby(key, amount)
        pipeline.expire(key, expires_in)
      end.first
    end
  rescue Redis::BaseError => error
    now = @clock.call
    @paused_until = now + PAUSE_AFTER_FAILURE_SECONDS
    report = @failure_reports.synchronize do
      due = now >= @next_failure_report_at
      @next_failure_report_at = now + FAILURE_REPORT_INTERVAL_SECONDS if due
      due
    end
    RequestLimitReports.capture(error) if report
    0
  end
end
