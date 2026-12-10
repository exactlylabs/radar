require "test_helper"

class PodStatusChannelTest < ActionCable::Channel::TestCase
  test "streams the pod status of the account the user belongs to" do
    UsersAccount.create!(user: users(:user1), account: accounts(:root), joined_at: Time.current)
    stub_connection(current_user: users(:user1), client: nil)

    subscribe

    assert_equal [PodStatusChannel.broadcasting_for(accounts(:root))], subscription.streams
  end

  test "streams the pod status of an account shared with the user's account" do
    UsersAccount.create!(user: users(:user1), account: accounts(:exportaccount), joined_at: Time.current)
    SharedAccount.create!(original_account_id: accounts(:root).id, shared_to_account_id: accounts(:exportaccount).id, shared_at: Time.current)
    stub_connection(current_user: users(:user1), client: nil)

    subscribe

    expected = [accounts(:exportaccount), accounts(:root)].map { |account| PodStatusChannel.broadcasting_for(account) }
    assert_equal expected.sort, subscription.streams.sort
  end

  test "streams no pod status of an account shared with the user's deleted account" do
    membership = UsersAccount.create!(user: users(:user1), account: accounts(:exportaccount), joined_at: Time.current)
    SharedAccount.create!(original_account_id: accounts(:root).id, shared_to_account_id: accounts(:exportaccount).id, shared_at: Time.current)
    accounts(:exportaccount).update!(deleted_at: Time.current)
    membership.update!(deleted_at: Time.current)
    stub_connection(current_user: users(:user1), client: nil)

    subscribe

    assert_no_streams
  end

  test "streams every pod's status to a super user" do
    stub_connection(current_user: users(:superuser1), client: nil)

    subscribe

    assert_equal [PodStatusChannel.broadcasting_for(:all_pods)], subscription.streams
  end

  test "streams no pod status to a socket with no user" do
    stub_connection(current_user: nil, client: clients(:pod1))

    subscribe

    assert_no_streams
  end
end
