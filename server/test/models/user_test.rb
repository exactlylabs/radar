require "test_helper"

class UserTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  test "a new pending download is announced on that user's export stream" do
    user = users(:user1)

    user.update!(pending_downloads: ["all-data-1.zip"])

    assert_broadcast_on ExportsChannel.broadcasting_for(user), { has_pending_downloads: true }
  end
end
