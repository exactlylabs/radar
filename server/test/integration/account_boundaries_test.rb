require "test_helper"
require Rails.root.join("db/migrate/20261011120000_replace_aggregated_measurement_views_with_tables").to_s

class AccountBoundariesTest < ActionDispatch::IntegrationTest
  setup do
    join users(:user1), accounts(:root)
    join users(:user2), accounts(:other)
    sign_in_as users(:user1)
    set_up_geocoder
  end

  test "search lists no pods or networks of an account the user cannot use" do
    get search_path(q: "o", account_id: accounts(:other).id, format: :turbo_stream)

    assert_response :success
    assert_no_match "podother", response.body
    assert_no_match "Online Other", response.body
  end

  test "search across all accounts lists the user's pods and networks and none of another user's" do
    get search_path(q: "o", account_id: -1, format: :turbo_stream)

    assert_response :success
    assert_match "pod1", response.body
    assert_match "Online 1", response.body
    assert_no_match "podother", response.body
    assert_no_match "Online Other", response.body
  end

  test "search in an account the user can use lists its pods and networks" do
    get search_path(q: "o", account_id: accounts(:root).id, format: :turbo_stream)

    assert_response :success
    assert_match "pod1", response.body
    assert_match "Online 1", response.body
  end

  test "editing a network does not move it to an account the user cannot use" do
    assert_raises(ActiveRecord::RecordNotFound) do
      put location_path(locations(:offline1)), params: { location: { account_id: accounts(:other).id }, format: :turbo_stream }
    end

    assert_equal accounts(:root), locations(:offline1).reload.account
    assert_equal [accounts(:root).id], locations(:offline1).clients.pluck(:account_id).uniq
  end

  test "editing a network in all accounts mode moves it and its pods to another account the user can use" do
    second = own_second_account
    cookies[:radar_current_account_id] = "-1"

    put location_path(locations(:offline1)), params: { location: { account_id: second.id }, format: :turbo_stream }

    assert_response :success
    assert_equal second, locations(:offline1).reload.account
    assert_equal [second.id], locations(:offline1).clients.pluck(:account_id).uniq
  end

  test "a guest of a shared account moves a network out of it into their own account and its pods follow" do
    share accounts(:other), with: accounts(:root)
    cookies[:radar_current_account_id] = "-1"

    put location_path(locations(:other_account_network)), params: { location: { account_id: accounts(:root).id }, format: :turbo_stream }

    assert_response :success
    assert_equal accounts(:root), locations(:other_account_network).reload.account
    assert_equal [accounts(:root).id], locations(:other_account_network).clients.pluck(:account_id).uniq
  end

  test "creating a network in all accounts mode in an account the user cannot use creates nothing" do
    cookies[:radar_current_account_id] = "-1"

    assert_raises(ActiveRecord::RecordNotFound) do
      post locations_path, params: { location: new_network(accounts(:other)), format: :turbo_stream }
    end

    assert_not accounts(:other).locations.exists?(name: "New Network")
  end

  test "creating a network in all accounts mode puts it in the chosen account the user can use" do
    second = own_second_account
    cookies[:radar_current_account_id] = "-1"

    post locations_path, params: { location: new_network(second), format: :turbo_stream }

    assert_response :success
    assert second.locations.exists?(name: "New Network")
  end

  test "creating a category in an account the user cannot use creates nothing" do
    assert_raises(ActiveRecord::RecordNotFound) do
      post categories_path, params: { category: new_category(accounts(:other)), format: :turbo_stream }
    end

    assert_not accounts(:other).categories.exists?(name: "New Category")
  end

  test "creating a category in an account the user can use adds it" do
    post categories_path, params: { category: new_category(accounts(:root)), format: :turbo_stream }

    assert_response :success
    assert accounts(:root).categories.exists?(name: "New Category")
  end

  test "importing categories copies none from an account the user cannot use" do
    assert_raises(ActiveRecord::RecordNotFound) do
      post import_categories_path, params: { account_categories: categories(:other_account_category).id.to_s, import_to: accounts(:root).id, format: :turbo_stream }
    end

    assert_not accounts(:root).categories.exists?(name: "Other Category")
  end

  test "importing categories copies none into an account the user cannot use" do
    assert_raises(ActiveRecord::RecordNotFound) do
      post import_categories_path, params: { account_categories: categories(:category1).id.to_s, import_to: accounts(:other).id, format: :turbo_stream }
    end

    assert_not accounts(:other).categories.exists?(name: "Category 1")
  end

  test "importing categories copies them into another account the user can use" do
    second = own_second_account

    post import_categories_path, params: { account_categories: own_categories_ids, import_to: second.id, format: :turbo_stream }

    assert_response :success
    assert_equal ["Category 1", "Category 2"], second.categories.order(:name).pluck(:name)
  end

  test "importing categories from the network form copies none from an account the user cannot use" do
    assert_raises(ActiveRecord::RecordNotFound) do
      post categories_import_path, params: { account_categories: categories(:other_account_category).id.to_s, import_to: accounts(:root).id, format: :turbo_stream }
    end

    assert_not accounts(:root).categories.exists?(name: "Other Category")
  end

  test "importing categories from the network form copies none into an account the user cannot use" do
    assert_raises(ActiveRecord::RecordNotFound) do
      post categories_import_path, params: { account_categories: categories(:category1).id.to_s, import_to: accounts(:other).id, format: :turbo_stream }
    end

    assert_not accounts(:other).categories.exists?(name: "Category 1")
  end

  test "importing categories from the network form for a network the user cannot use copies none" do
    second = own_second_account

    assert_raises(ActiveRecord::RecordNotFound) do
      post categories_import_path, params: { account_categories: own_categories_ids, import_to: second.id, network_id: locations(:other_account_network).id, format: :turbo_stream }
    end

    assert_empty second.categories
  end

  test "importing categories from the edit form of the user's network copies them and shows the network" do
    second = own_second_account

    post categories_import_path, params: { account_categories: own_categories_ids, import_to: second.id, network_id: locations(:online1).id, format: :turbo_stream }

    assert_response :success
    assert_match "Online 1", response.body
    assert_equal ["Category 1", "Category 2"], second.categories.order(:name).pluck(:name)
  end

  test "category search lists no categories of an account the user cannot use" do
    get location_category_search_path(account_id: accounts(:other).id, format: :turbo_stream)

    assert_response :success
    assert_no_match "Other Category", response.body
  end

  test "category search lists the categories of an account the user can use" do
    get location_category_search_path(account_id: accounts(:root).id, format: :turbo_stream)

    assert_response :success
    assert_match "Category 1", response.body
  end

  test "category dropdown lists no categories of an account the user cannot use" do
    get categories_open_dropdown_path(account_id: accounts(:other).id, format: :turbo_stream)

    assert_response :success
    assert_no_match "Other Category", response.body
  end

  test "category dropdown lists the categories of an account the user can use" do
    get categories_open_dropdown_path(account_id: accounts(:root).id, format: :turbo_stream)

    assert_response :success
    assert_match "Category 1", response.body
  end

  test "download chart of a pod the user cannot use is not found" do
    assert_raises(ActiveRecord::RecordNotFound) { get slim_client_download_speed_path(pod_id: clients(:other_account_pod).unix_user) }
  end

  test "upload chart of a pod the user cannot use is not found" do
    assert_raises(ActiveRecord::RecordNotFound) { get slim_client_upload_speed_path(pod_id: clients(:other_account_pod).unix_user) }
  end

  test "download chart of a network the user cannot use is not found" do
    assert_raises(ActiveRecord::RecordNotFound) { get slim_network_download_speed_path(id: locations(:other_account_network).id) }
  end

  test "upload chart of a network the user cannot use is not found" do
    assert_raises(ActiveRecord::RecordNotFound) { get slim_network_upload_speed_path(id: locations(:other_account_network).id) }
  end

  test "download chart of the user's pod is shown" do
    create_chart_functions

    get slim_client_download_speed_path(pod_id: clients(:pod1).unix_user)

    assert_response :success
  end

  test "upload chart of the user's pod is shown" do
    create_chart_functions

    get slim_client_upload_speed_path(pod_id: clients(:pod1).unix_user)

    assert_response :success
  end

  test "download chart of the user's network is shown" do
    create_chart_functions

    get slim_network_download_speed_path(id: locations(:online1).id)

    assert_response :success
  end

  test "upload chart of the user's network is shown" do
    create_chart_functions

    get slim_network_upload_speed_path(id: locations(:online1).id)

    assert_response :success
  end

  private

  def join(user, account)
    UsersAccount.create!(user: user, account: account, joined_at: Time.current, invited_at: Time.current)
  end

  def create_chart_functions
    migration = ReplaceAggregatedMeasurementViewsWithTables.new
    migration.suppress_messages { migration.create_functions }
  end

  def share(account, with:)
    SharedAccount.create!(original_account_id: account.id, shared_to_account_id: with.id, shared_at: Time.current)
  end

  def own_second_account
    Account.create!(name: "Second Account", account_type: :organization).tap { |account| join(users(:user1), account) }
  end

  def own_categories_ids
    "#{categories(:category1).id},#{categories(:category2).id}"
  end

  def new_network(account)
    { name: "New Network", address: "New Address", account_id: account.id }
  end

  def new_category(account)
    { name: "New Category", color_hex: "#123456", account_id: account.id }
  end
end
