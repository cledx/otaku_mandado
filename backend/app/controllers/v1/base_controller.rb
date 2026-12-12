# frozen_string_literal: true

module V1
  # All v1 resources except public landing require a valid JWT (Devise).
  class BaseController < ApplicationController
    before_action :authenticate_user!

    rescue_from ActiveRecord::RecordNotFound, with: :render_not_found

    private

    def admin?
      current_user&.role == "admin"
    end

    # Use as a before_action on admin-only controllers or actions.
    def require_admin!
      return if admin?

      render json: { error: "forbidden" }, status: :forbidden
    end

    def render_not_found
      render json: { error: "not_found" }, status: :not_found
    end
  end
end
