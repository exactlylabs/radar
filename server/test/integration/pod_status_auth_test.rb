require "test_helper"

class PodStatusAuthTest < ActionDispatch::IntegrationTest
  setup do
    @pod = clients(:pod1)
    @pod.update_columns(secret_digest: BCrypt::Password.create("aB3dE5fG7hJ", cost: BCrypt::Engine::MIN_COST))
  end

  def post_status(unix_user, secret)
    token = Base64.strict_encode64("#{unix_user}:#{secret}")
    post status_client_path(unix_user), headers: { "Authorization" => "ClientToken #{token}" }, as: :json
  end

  test "a pod whose secret was hashed at the minimum cost reports its status with that secret" do
    post_status(@pod.unix_user, "aB3dE5fG7hJ")

    assert_response :ok
    assert_not_nil @pod.reload.pinged_at
  end

  test "a pod reporting its status with another secret is refused" do
    post_status(@pod.unix_user, "aB3dE5fG7hK")

    assert_response :forbidden
  end
end
