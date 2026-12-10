require "test_helper"
require "minitest/mock"

class ApplicationLayoutTest < ActionDispatch::IntegrationTest
  ACCOUNT_NAME = "Back\\slash \"double\" 'single' </script> line\nbreak\\"
  USER_EMAIL = "back\\slash\"double\"'single'</script>@example.com"

  setup do
    @account = Account.create!(name: ACCOUNT_NAME, account_type: :organization)
    @user = User.create!(first_name: "Layout", last_name: "User", email: USER_EMAIL, password: "password1234", confirmed_at: Time.current)
    UsersAccount.create!(user: @user, account: @account, joined_at: Time.now)
    sign_in @user
  end

  test "layout scripts carry the account name and user email exactly" do
    Rails.env.stub(:production?, true) do
      get users_account_index_path
    end

    assert_response :ok
    assert_equal USER_EMAIL, @user.reload.email
    assert_equal ACCOUNT_NAME, string_literal_after("name: ", script_containing("Sentry.setContext"))
    assert_equal USER_EMAIL, string_literal_after("email: ", script_containing("Sentry.setUser"))
    assert_equal USER_EMAIL, string_literal_after("userEmail: ", script_containing("currentUserEmail"))
  end

  test "layout script carries an empty user email when signed out" do
    sign_out @user

    get new_user_session_path

    assert_response :ok
    assert_equal "", string_literal_after("userEmail: ", script_containing("currentUserEmail"))
  end

  private

  def script_containing(text)
    script = Nokogiri::HTML(response.body).css("script").find { |s| s.text.include?(text) }
    assert script, "no script contains #{text}"
    script.text
  end

  def string_literal_after(key, script)
    literal = script[/#{Regexp.escape(key)}("(?:[^"\\\n]|\\.)*")/, 1]
    assert literal, "no double-quoted string literal after #{key.inspect} in:\n#{script}"
    JSON.parse(literal)
  end
end
