require "test_helper"

class ExportsAllTest < ActionDispatch::IntegrationTest
  setup do
    UsersAccount.create!(user: users(:user1), account: accounts(:exportaccount), joined_at: Time.current)
    sign_in users(:user1)
  end

  test "a GET to /exports/all is not found and queues no export" do
    with_exceptions_rendered do
      assert_no_enqueued_jobs(only: AllExportsJob) { get "/exports/all", as: :json }
    end

    assert_response :not_found
  end

  test "a POST to /exports/all without a CSRF token is refused" do
    with_forgery_protection do
      with_exceptions_rendered do
        assert_no_enqueued_jobs(only: AllExportsJob) { post "/exports/all", as: :json }
      end
    end

    assert_response :unprocessable_entity
  end

  test "a POST to /exports/all with the page's CSRF token queues the export" do
    with_forgery_protection do
      get "/clients"
      token = css_select('meta[name="csrf-token"]').first["content"]

      assert_enqueued_with(job: AllExportsJob) do
        post "/exports/all", headers: { "X-CSRF-Token" => token }, as: :json
      end
    end

    assert_response :success
  end

  private

  def with_forgery_protection
    previous = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = previous
  end

  def with_exceptions_rendered
    env_config = Rails.application.env_config
    previous = env_config["action_dispatch.show_exceptions"]
    env_config["action_dispatch.show_exceptions"] = true
    yield
  ensure
    env_config["action_dispatch.show_exceptions"] = previous
  end
end
