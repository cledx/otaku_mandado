# frozen_string_literal: true

module V1
  # Navbar data. Allowed before a required password change so the SPA can
  # read must_change_password and send the user to Change Password.
  class NavContextController < BaseController
    skip_before_action :require_password_changed!

    def show
      render json: { data: NavVisibility.new(current_user).as_json }, status: :ok
    end
  end
end
