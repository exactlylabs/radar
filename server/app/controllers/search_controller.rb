class SearchController < ApplicationController
  before_action :authenticate_user!

  def index
    @query = params[:q]
    @results = Hash.new
    accounts = policy_scope(Account)
    accounts = accounts.where(id: params[:account_id]) if params[:account_id].present? && !is_all_accounts_id(params[:account_id])
    if @query.present?
      @results[:accounts] = policy_scope(Account).where("name ILIKE ?", "%#{@query}%")
      @results[:pods] = Client.where(account_id: accounts.select(:id)).where("unix_user ILIKE ? OR register_label ILIKE ?", "%#{@query}%", "%#{@query}%")
      @results[:locations] = Location.where(account_id: accounts.select(:id)).where("name ILIKE ?", "%#{@query}%")
    end
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_back fallback_location: root_path }
    end
  end

end