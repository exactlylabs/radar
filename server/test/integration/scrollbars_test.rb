require "test_helper"

class ScrollbarsTest < ActionDispatch::IntegrationTest
  SCROLLBAR_STYLE = /scrollbar-width|scrollbar-color|::-webkit-scrollbar/

  test "the app leaves every scrollbar to the browser" do
    stylesheets = ["/users/sign_in", "/supported-browsers", "/TBP", "/check/pod1"].flat_map { |path| stylesheets_linked_by(path) }
    UsersAccount.create!(user: users(:user1), account: accounts(:root), joined_at: Time.current)
    sign_in users(:user1)
    stylesheets += stylesheets_linked_by(users_account_index_path)
    assert_not_empty stylesheets

    stylesheets.uniq.each do |href|
      get href
      assert_response :ok
      rules = response.body.scan(/[^{}]*\{[^{}]*\}/).grep(SCROLLBAR_STYLE)
      assert_empty rules, "#{href} styles scrollbars"
    end
  end

  private

  def stylesheets_linked_by(path)
    get path
    assert_response :ok, path
    css_select("link[rel=stylesheet]").map { |link| link["href"] }.select { |href| href.start_with?("/") }
  end
end
