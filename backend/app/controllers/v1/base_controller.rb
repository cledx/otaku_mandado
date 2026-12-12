# frozen_string_literal: true

module V1
  # All v1 resources except public landing require a valid JWT (Devise).
  class BaseController < ApplicationController
    before_action :authenticate_user!
    before_action :require_password_changed!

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

    # Accounts created with the default password can't use the API until they
    # change it (PATCH /users, which is outside v1).
    def require_password_changed!
      return unless current_user&.must_change_password?

      render json: { error: "password_change_required" }, status: :forbidden
    end

    def render_not_found
      render json: { error: "not_found" }, status: :not_found
    end
  end
end
