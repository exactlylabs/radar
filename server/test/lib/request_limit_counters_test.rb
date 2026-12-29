require "test_helper"
require "socket"

class RequestLimitCountersTest < ActiveSupport::TestCase
  include RequestLimitsTestHelper

  setup do
    @now = 0
    @counters = RequestLimitCounters.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379"), connections: 1, clock: -> { @now })
    @prefix = "request-limit-counters-test:#{SecureRandom.hex(8)}"
    REDIS.set("#{@prefix}:not-a-number", "x")
  end

  teardown do
    REDIS.scan_each(match: "#{@prefix}:*").each_slice(100) { |keys| REDIS.del(*keys) }
  end

  test "for ten seconds after a Redis error, counts skip Redis and come back as zero" do
    assert_equal 0, @counters.increment("#{@prefix}:not-a-number", 1, expires_in: 60)

    @now += 9.9
    3.times { assert_equal 0, @counters.increment("#{@prefix}:address", 1, expires_in: 60) }

    assert_nil REDIS.get("#{@prefix}:address")
  end

  test "ten seconds after a Redis error, counting resumes" do
    @counters.increment("#{@prefix}:not-a-number", 1, expires_in: 60)

    @now += 10

    assert_equal [1, 2], 2.times.map { @counters.increment("#{@prefix}:address", 1, expires_in: 60) }
  end

  test "Redis errors in five minutes send one Sentry event, however many counts fail at once, and an error after that sends one more" do
    silent_redis = TCPServer.new("127.0.0.1", 0)
    failures = <<~RUBY
      require "sentry/test_helper"
      include Sentry::TestHelper
      setup_sentry_test
      now = 0
      counters = RequestLimitCounters.new(url: "redis://127.0.0.1:#{silent_redis.addr[1]}", connections: 5, clock: -> { now })
      reported = [0, 10, 290, 300].map do |seconds|
        now = seconds
        5.times.map { Thread.new { counters.increment("address", 1, expires_in: 60) } }.each(&:join)
        sentry_events.size
      end
      puts JSON.generate(reported: reported)
    RUBY

    assert_equal [1, 1, 1, 2], run_in_app(failures)["reported"]
  ensure
    silent_redis&.close
  end
end
