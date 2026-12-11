require "test_helper"

class SignOutSocketsTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  test "signing out disconnects the user's sockets" do
    user = users(:user1)
    sign_in user

    delete users_custom_sign_out_path

    assert_redirected_to root_path
    assert_broadcast_on "action_cable/#{user.to_gid_param}", { type: "disconnect" }
  end

  test "signing out through the Devise sign out route disconnects the user's sockets" do
    user = users(:user1)
    sign_in user

    delete destroy_user_session_path

    assert_redirected_to root_path
    assert_broadcast_on "action_cable/#{user.to_gid_param}", { type: "disconnect" }
  end

  test "the next request of a session whose user was locked disconnects the user's sockets" do
    user = users(:user1)
    sign_in user
    get edit_user_registration_path
    assert_response :success
    user.lock_access!

    assert_broadcast_on("action_cable/#{user.to_gid_param}", { type: "disconnect" }) do
      get edit_user_registration_path
    end
    assert_redirected_to new_user_session_path
  end

  test "signing out with no logged-in user disconnects no socket" do
    streams = broadcast_streams { delete users_custom_sign_out_path }

    assert_redirected_to root_path
    assert_empty streams
  end
end
