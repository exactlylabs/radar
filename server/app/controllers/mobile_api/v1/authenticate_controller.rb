module MobileApi::V1
  class AuthenticateController < ApiController
    skip_before_action :authenticate!, only: [:new_code, :get_token]

    REFUSED_CODES = {
      invalid: { status: 401, error: "Validation code is invalid." },
      expired: { status: 401, error: "Validation code has expired." },
      too_many_attempts: { status: 429, error: "Too many attempts with this code. Request a new code." },
    }

    def new_code
      code = EmailVerificationCode.issue(new_code_params)
      if code.errors.of_kind?(:email, :too_many_codes)
        return render json: {
          error: "Too many codes were sent to this email. Try again later.",
          error_code: "too_many_codes"
        }, status: 429
      end
      if code.errors.present?
        return render_error_for(code)
      end

      MobileMailer.with(verification_code: code).verification_code_email.deliver_later
      head(202)
    end

    def get_token
      code = EmailVerificationCode.latest_for_device(get_token_params[:device_id])
      outcome = code.nil? ? :invalid : code.spend_try(get_token_params[:code])
      if outcome != :accepted
        refusal = REFUSED_CODES.fetch(outcome)
        return render json: { error: refusal[:error], error_code: outcome.to_s }, status: refusal[:status]
      end

      User.transaction do
        code.expire!
        user = User.find_by_email(code.email)
        if user.nil?
          user = User.create!(email: code.email, pods_access: false, confirmed_at: Time.current)
        end
        device_session = user.mobile_user_devices.find_by_device_id(code.device_id)
        if device_session.nil?
          device_session = MobileUserDevice.create!(user: user, device_id: code.device_id)
        end
        render json: {
          token: device_session.token
        }, status: 200
      end
    end

    private

    def new_code_params
      params.permit(:email, :device_id)
    end

    def get_token_params
      params.permit(:device_id, :code)
    end
  end
end
