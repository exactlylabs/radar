module MobileApi::V1
 class UserController < ApiController

  # GET /mobile_api/v1/user/settings
  def get_settings
    render_account_settings(@current_user.mobile_account_settings)
  end

  # PATCH /mobile_api/v1/user/settings
  def patch_settings
    account_settings = @current_user.mobile_account_settings

    _params = patch_settings_params.to_h

    if _params[:home_latitude].present? && _params[:home_longitude].present?
        point = "POINT(#{_params[:home_longitude]} #{_params[:home_latitude]})"
        _params = _params.merge({home_lonlat: point})
    end

    account_settings.update(_params.except(:home_latitude, :home_longitude))
    if account_settings.errors.present?
      return render_error_for(account_settings)
    end

    render_account_settings(account_settings)
  end

  private

  def patch_settings_params
    params.permit(
      :home_latitude,
      :home_longitude,
      :mobile_monthly_cost,
      :fixed_expected_download,
      :fixed_expected_upload,
      :fixed_monthly_cost
    )
  end

  def render_account_settings(settings)
    data = settings.as_json(except: [:home_lonlat, :id, :user_id])
    data[:home_latitude] = settings.home_lonlat.latitude
    data[:home_longitude] = settings.home_lonlat.longitude
    return render json: data, status: 200
  end
 end
end
