require "test_helper"

class UsersAccountControllerTest < ActionDispatch::IntegrationTest
  setup do
    @account = accounts(:root)
    @user = users(:user1)
    UsersAccount.create!(user: @user, account: @account, joined_at: Time.now)
    add_member("zed", "zed@members.test")
    add_member("Amy", "amy@members.test")
    add_member("mia", "mia@members.test")
    sign_in @user
  end

  test "members list sorts by first name ascending for asc in any case" do
    ["asc", "ASC", "Asc"].each do |order|
      get users_account_index_path, params: { order: order, status: "joined" }

      assert_response :ok
      assert_equal ["amy@members.test", "mia@members.test", "zed@members.test"], member_emails_in_page_order
    end
  end

  test "members list sorts by first name descending for desc in any case" do
    ["desc", "DESC"].each do |order|
      get users_account_index_path, params: { order: order, status: "joined" }

      assert_response :ok
      assert_equal ["zed@members.test", "mia@members.test", "amy@members.test"], member_emails_in_page_order
    end
  end

  test "members list answers bad request for an order other than asc or desc" do
    ["asc nulls first", "desc, users.id", "sideways", ["asc"]].each do |order|
      get users_account_index_path, params: { order: order }

      assert_response :bad_request, "order=#{order.inspect}"
    end
  end

  private

  def add_member(first_name, email)
    member = User.create!(first_name: first_name, last_name: "Member", email: email, password: "password1234", confirmed_at: Time.current)
    UsersAccount.create!(user: member, account: @account, joined_at: Time.now)
  end

  def member_emails_in_page_order
    emails = ["amy@members.test", "mia@members.test", "zed@members.test"]
    emails.select { |email| response.body.include?(email) }.sort_by { |email| response.body.index(email) }
  end
end
