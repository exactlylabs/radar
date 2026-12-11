require 'test_helper'

class UpdateGroupsControllerTest < ActionDispatch::IntegrationTest
  setup do
    UsersAccount.create!(user: users(:user1), account: accounts(:root), joined_at: Time.now, invited_at: Time.now)
  end

  test 'only a super user with super powers on creates a release group' do
    params = { update_group: { name: 'Early Adopters' } }

    sign_in_as users(:user1)
    assert_raises(Pundit::NotAuthorizedError) { post update_groups_url, params: params }
    assert_nil UpdateGroup.find_by(name: 'Early Adopters')
    sign_in_as users(:user1)
    assert_raises(Pundit::NotAuthorizedError) { get new_update_group_url }

    sign_in_as users(:superuser1)
    cookies['radar_super_user_disabled'] = 'true'
    assert_raises(Pundit::NotAuthorizedError) { post update_groups_url, params: params }
    assert_nil UpdateGroup.find_by(name: 'Early Adopters')
    sign_in_as users(:superuser1)
    assert_raises(Pundit::NotAuthorizedError) { get new_update_group_url }

    sign_in_as users(:superuser1)
    cookies.delete('radar_super_user_disabled')
    post update_groups_url, params: params
    assert UpdateGroup.exists?(name: 'Early Adopters')
  end
end
