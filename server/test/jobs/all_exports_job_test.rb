require "test_helper"

class AllExportsJobTest < ActiveJob::TestCase
  include ActionCable::TestHelper

  test "sends the export's progress and download link only to the user who asked" do
    user = users(:user1)

    streams = Dir.mktmpdir do |dir|
      filename = File.join(dir, "all-data-1.zip")
      user.update!(pending_downloads: [filename])
      broadcast_streams { AllExportsJob.perform_now(user, filename, "http://example.org") }
    end

    messages = broadcasts(ExportsChannel.broadcasting_for(user)).map { |message| ActiveSupport::JSON.decode(message) }
    progress = messages.filter_map { |message| message["progress"] }
    url = "http://example.org" + Rails.application.routes.url_helpers.rails_blob_path(user.downloads.last, only_path: true)
    assert_equal [ExportsChannel.broadcasting_for(user)], streams.uniq
    assert_includes messages, { "url" => url }
    assert_equal 0, progress.first
    assert_equal 100, progress.last
  end
end
