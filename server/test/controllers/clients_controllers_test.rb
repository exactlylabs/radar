require 'test_helper'

class ClientsControllersTest < ActionDispatch::IntegrationTest
  setup do
    UsersAccount.create!(user_id: users(:superuser1).id, account_id: accounts(:root).id, joined_at: Time.now,
                         invited_at: Time.now)
    UsersAccount.create!(user_id: users(:user1).id, account_id: accounts(:root).id, joined_at: Time.now,
                         invited_at: Time.now)
    sign_in_as users(:superuser1)
    feature_flags(:networks).update(generally_available: true)
    set_up_geocoder
  end

  test 'when get no_account details and super user expect success' do
    get client_url(clients(:no_account).unix_user)
    assert_response :success
  end

  test 'when get no_account details and non super user expect not found' do
    sign_in_as users(:user1)
    assert_raises(ActiveRecord::RecordNotFound) do
      get client_url(clients(:no_account).unix_user)
    end
  end

  test 'when pod released from details page expect redirection' do
    delete release_client_url(clients(:pod1).unix_user),
           headers: { 'HTTP_REFERER' => client_url(clients(:pod1).unix_user) }
    assert_redirected_to clients_url
  end

  test 'when pod released expect state cleared' do
    clients(:pod1).update!(
      download_avg: 10,
      upload_avg: 10,
      data_cap_max_usage: 100,
      data_cap_periodicity: :weekly,
      data_cap_current_period_usage: 5,
      data_cap_current_period: Time.now,
      scheduling_periodicity: :scheduler_daily,
      scheduling_amount_per_period: 5,
      scheduling_tests_in_period: 10,
      scheduling_period_end: Time.now,
      measurements_count: 100,
      measurements_download_sum: 444,
      measurements_upload_sum: 444,
      test_allowed_time_start: Time.now,
      test_allowed_time_end: Time.now,
      test_allowed_time_tz: 'America/Sao_Paulo',
      register_label: 'Test'
    )
    delete release_client_url(clients(:pod1).unix_user),
           headers: { 'HTTP_REFERER' => client_url(clients(:pod1).unix_user) }

    clients(:pod1).reload
    assert_nil clients(:pod1).account
    assert_nil clients(:pod1).location
    assert_nil clients(:pod1).user
    assert_nil clients(:pod1).autonomous_system
    assert_nil clients(:pod1).download_avg
    assert_nil clients(:pod1).upload_avg
    assert_nil clients(:pod1).data_cap_max_usage
    assert_equal clients(:pod1).data_cap_periodicity, 'daily'
    assert_equal clients(:pod1).data_cap_current_period_usage, 0
    assert_nil clients(:pod1).data_cap_current_period
    assert_equal clients(:pod1).scheduling_periodicity, 'scheduler_hourly'
    assert_equal clients(:pod1).scheduling_amount_per_period, 1
    assert_equal clients(:pod1).scheduling_tests_in_period, 0
    assert_nil clients(:pod1).scheduling_period_end
    assert_equal clients(:pod1).measurements_count, 0
    assert_equal clients(:pod1).measurements_download_sum, 0
    assert_equal clients(:pod1).measurements_upload_sum, 0
    assert_nil clients(:pod1).test_allowed_time_start
    assert_nil clients(:pod1).test_allowed_time_end
    assert_nil clients(:pod1).test_allowed_time_tz
    assert_nil clients(:pod1).register_label
  end

  test 'when bulk deleted expect account, location, user, and isp set to nil' do
    delete bulk_delete_clients_url, params: { ids: [clients(:pod1).unix_user, clients(:pod2).unix_user].to_json }

    clients(:pod1).reload
    clients(:pod2).reload
    assert_nil clients(:pod1).account
    assert_nil clients(:pod1).location
    assert_nil clients(:pod1).user
    assert_nil clients(:pod1).autonomous_system

    assert_nil clients(:pod2).account
    assert_nil clients(:pod2).location
    assert_nil clients(:pod2).user
    assert_nil clients(:pod2).autonomous_system
  end

  test 'when pod claimed by account_id 96, users can still claim it' do
    acc = Account.create!(id: 96, name: 'Exactly Staging')
    pod = clients(:pod1)
    pod.account = acc
    pod.user = users(:superuser1)
    pod.save!

    sign_in_as(users(:user1))
    post check_claimed_pod_clients_url, params: { pod_id: pod.unix_user }, as: :turbo_stream
    assert_response 200
    assert_turbo_stream action: 'update', target: 'claim-pods-input'

    post add_claimed_pods_to_account_and_network_clients_url,
         params: { pods_ids: pod.unix_user, account_id: accounts(:root).id, network_id: locations(:online1).id,
                   location: { name: '' } }, as: :turbo_stream
    assert_response :success
    assert_not_includes response.body, 'There has been an error'
  end

  test 'when pod claimed by account_id != 96, users cant claim it' do
    acc = Account.create!(id: 95, name: 'Exactly Staging')
    pod = clients(:pod1)
    pod.account = acc
    pod.user = users(:superuser1)
    pod.save!

    sign_in_as(users(:user1))
    post check_claimed_pod_clients_url, params: { pod_id: pod.unix_user }, as: :turbo_stream
    assert_response 200
    assert_select 'body', /The pod you're trying to add appears to have already been claimed by someone else/
    assert_turbo_stream action: 'update', target: 'claim-pods-error'
  end

  test 'move_a_pod leaves a pod of another account in place' do
    pod = other_account_pod
    sign_in_as users(:user1)

    assert_raises(ActiveRecord::RecordNotFound) do
      put move_a_pod_clients_url, params: { unix_user: pod.unix_user, network_id: locations(:online1).id },
                                  as: :turbo_stream
    end

    pod.reload
    assert_equal other_account, pod.account
    assert_equal other_network, pod.location
  end

  test 'move_a_pod keeps a pod of the caller out of a network of another account' do
    network = other_network
    pod = clients(:pod1)
    sign_in_as users(:user1)

    assert_raises(ActiveRecord::RecordNotFound) do
      put move_a_pod_clients_url, params: { unix_user: pod.unix_user, network_id: network.id }, as: :turbo_stream
    end

    pod.reload
    assert_equal accounts(:root), pod.account
    assert_nil pod.location
  end

  test 'move_a_pod moves a pod of the caller into a network of the caller' do
    pod = clients(:pod1)
    sign_in_as users(:user1)

    put move_a_pod_clients_url, params: { unix_user: pod.unix_user, network_id: locations(:online1).id },
                                as: :turbo_stream

    assert_response :success
    assert_equal locations(:online1), pod.reload.location
  end

  test 'the add pod and move pod modals do not show a network of another account' do
    network = other_network
    sign_in_as users(:user1)

    assert_raises(ActiveRecord::RecordNotFound) do
      get get_how_to_add_pod_modal_clients_url(network_id: network.id), headers: { 'Turbo-Frame' => 'add_pod_modal' }
    end
    sign_in_as users(:user1)
    assert_raises(ActiveRecord::RecordNotFound) do
      get get_move_a_pod_modal_clients_url(network_id: network.id), as: :turbo_stream
    end
  end

  test 'adding pods leaves every pod in place when one belongs to another account' do
    new_pod = clients(:no_account)
    other_pod = other_account_pod
    sign_in_as users(:user1)

    add_pods_to_online1(new_pod, other_pod)

    other_pod.reload
    assert_equal other_account, other_pod.account
    assert_equal other_network, other_pod.location
    assert_equal other_owner, other_pod.user
    new_pod.reload
    assert_nil new_pod.account
    assert_nil new_pod.location
    assert_nil new_pod.user
    assert_includes response.body, 'There has been an error adding your new pod'
  end

  test 'adding a new pod claims it into the chosen account and network' do
    pod = clients(:no_account)
    sign_in_as users(:user1)

    add_pods_to_online1(pod)

    assert_response :success
    assert_not_includes response.body, 'There has been an error'
    pod.reload
    assert_equal accounts(:root), pod.account
    assert_equal locations(:online1), pod.location
    assert_equal users(:user1), pod.user
  end

  test 'adding a pod from another account of the caller moves it' do
    second_account = Account.create!(name: 'Second Account', account_type: :organization)
    UsersAccount.create!(user: users(:user1), account: second_account, joined_at: Time.now, invited_at: Time.now)
    pod = clients(:pod2)
    pod.update!(account: second_account)
    sign_in_as users(:user1)

    add_pods_to_online1(pod)

    assert_response :success
    assert_not_includes response.body, 'There has been an error'
    pod.reload
    assert_equal accounts(:root), pod.account
    assert_equal locations(:online1), pod.location
  end

  test 'a pod in account 96 can still be checked and added' do
    pod = clients(:pod2)
    pod.update!(account: Account.create!(id: 96, name: 'Exactly Staging'), user: other_owner)
    sign_in_as users(:user1)

    post check_claimed_pod_clients_url, params: { pod_id: pod.unix_user }, as: :turbo_stream
    assert_turbo_stream action: 'update', target: 'claim-pods-input'

    add_pods_to_online1(pod)

    assert_response :success
    assert_not_includes response.body, 'There has been an error'
    pod.reload
    assert_equal accounts(:root), pod.account
    assert_equal locations(:online1), pod.location
  end

  test 'a pod of another account with no claiming user stays with that account' do
    pod = clients(:unclaimed)
    pod.update!(account: other_account)
    claim_params = { id: pod.unix_user, name: 'Claimed Pod', account_id: accounts(:root).id }
    sign_in_as users(:user1)

    post claim_clients_url, params: claim_params, as: :json
    assert_response :unprocessable_entity
    post claim_pod_onboarding_clients_url, params: claim_params, as: :turbo_stream

    pod.reload
    assert_equal other_account, pod.account
    assert_nil pod.user

    post check_claim_clients_url, params: { id: pod.unix_user }, as: :json
    assert_response :bad_request

    post check_claimed_pod_clients_url, params: { pod_id: pod.unix_user }, as: :turbo_stream
    assert_match(/already been claimed by someone else/, response.body)
  end

  test 'check_claim answers a claimable pod with an empty body' do
    sign_in_as users(:user1)

    post check_claim_clients_url, params: { id: clients(:no_account).unix_user }, as: :json

    assert_response :ok
    assert_equal({}, response.parsed_body)
  end

  test 'move_claimed_pod does not list a pod of another account' do
    pod = other_account_pod
    sign_in_as users(:user1)

    assert_raises(ActiveRecord::RecordNotFound) do
      post move_claimed_pod_clients_url, params: { pod_id: pod.unix_user, pods_count: 0 }, as: :turbo_stream
    end
  end

  test 'a new network takes no category of another account' do
    category = Category.create!(name: 'Other Category', color_hex: '#00ff00', account: other_account)
    pod = clients(:pod1)
    sign_in_as users(:user1)

    put client_url(pod.unix_user), params: {
      account_id: accounts(:root).id,
      network_assignment_type: PodsHelper::PodAssignmentType::NewNetwork,
      categories: category.id.to_s,
      location: { name: 'Categorized Network', address: 'New Address', account_id: accounts(:root).id }
    }, as: :html

    assert_empty category.locations
    assert_nil Location.find_by(name: 'Categorized Network')
    assert_nil pod.reload.location
  end

  test 'remove_from_network clears the network only on a POST for a pod of the caller' do
    pod = clients(:offline_with_autonomous_system_and_location)
    other_pod = other_account_pod
    sign_in_as users(:user1)

    assert_raises(ActionController::RoutingError) do
      get remove_from_network_client_url(pod.unix_user), as: :turbo_stream
    end
    assert_equal locations(:offline1), pod.reload.location

    sign_in_as users(:user1)
    get location_clients_url(locations(:offline1))
    assert_select 'a[href=?][data-method=post]', remove_from_network_client_path(pod.unix_user)

    post remove_from_network_client_url(pod.unix_user), as: :turbo_stream
    assert_nil pod.reload.location

    assert_raises(ActiveRecord::RecordNotFound) do
      post remove_from_network_client_url(other_pod.unix_user), as: :turbo_stream
    end
    assert_equal other_network, other_pod.reload.location

    pod_in_network = clients(:online_with_autonomous_system_and_location)
    ActionController::Base.allow_forgery_protection = true
    begin
      assert_raises(ActionController::InvalidAuthenticityToken) do
        post remove_from_network_client_url(pod_in_network.unix_user), as: :turbo_stream
      end
    ensure
      ActionController::Base.allow_forgery_protection = false
    end
    assert_equal locations(:offline1), pod_in_network.reload.location
  end

  test 'bulk_update_release_group changes release groups for super users only' do
    pod = clients(:pod1)
    params = { ids: [pod.unix_user].to_json, update_group_id: update_groups(:main).id }
    sign_in_as users(:user1)

    assert_raises(ActiveRecord::RecordNotFound) do
      post bulk_update_release_group_clients_url, params: params, as: :turbo_stream
    end
    assert_nil pod.reload.update_group

    sign_in_as users(:superuser1)
    post bulk_update_release_group_clients_url, params: params, as: :turbo_stream
    assert_equal update_groups(:main), pod.reload.update_group
  end

  private

  def other_account
    @other_account ||= Account.create!(name: 'Other Account', account_type: :organization)
  end

  def other_owner
    @other_owner ||= User.create!(first_name: 'Other', last_name: 'Owner', email: 'other.owner@e.com',
                                  password: 'otherowner1234', confirmed_at: Time.current).tap do |user|
      UsersAccount.create!(user: user, account: other_account, joined_at: Time.now, invited_at: Time.now)
    end
  end

  def other_network
    @other_network ||= Location.create!(name: 'Other Network', address: 'New Address', account: other_account,
                                        user: other_owner)
  end

  def other_account_pod
    clients(:pod3).tap { |pod| pod.update!(account: other_account, location: other_network, user: other_owner) }
  end

  def add_pods_to_online1(*pods)
    post confirm_moving_claimed_pods_to_account_and_network_clients_url,
         params: { pods_ids: pods.map(&:unix_user).join(','), account_id: accounts(:root).id,
                   network_assignment_type: PodsHelper::PodAssignmentType::ExistingNetwork,
                   network_id: locations(:online1).id, location: { name: '' }.to_json },
         headers: { 'HTTP_REFERER' => clients_url }, as: :turbo_stream
  end
end
