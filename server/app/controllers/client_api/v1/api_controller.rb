module ClientApi
  module V1
    class ApiController < ActionController::Base
      skip_forgery_protection
      before_action :set_client
      before_action :check_allowed_origin
      after_action :set_cors_headers

      def too_many_requests
        self.status, refusal_headers, self.response_body = request.env.fetch("request_limits.refusal")
        response.headers.merge!(refusal_headers)
      end

      def check_preflight
        head :no_content
      end

      protected

      def set_client
        @widget_client = WidgetClient.where(id: params[:client_id]).first
        @widget_client ||= WidgetClient.find_by_client_name('ExactlyLabs')
      end

      def check_allowed_origin
        return if request.origin.nil? || Rails.configuration.x.client_api_allowed_origins.include?(request.origin)

        head :forbidden
      end

      def set_cors_headers
        response.set_header('Access-Control-Allow-Origin', request.origin) if request.origin
        response.set_header('Access-Control-Allow-Methods', 'OPTIONS, GET, POST, PUT')
        response.set_header('Access-Control-Allow-Headers', 'Origin, Content-Type')
      end
    end
  end
end
