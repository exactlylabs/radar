module RequestLimitReports
  def self.capture(event, **options)
    Sentry.with_scope do |scope|
      scope.clear
      event.is_a?(Exception) ? Sentry.capture_exception(event, **options) : Sentry.capture_message(event, **options)
    end
  end
end
