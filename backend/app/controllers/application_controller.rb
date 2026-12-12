# frozen_string_literal: true

# Root API controller. Devise helpers are included for JWT-authenticated v1 routes.
# Devise's own controllers inherit from this too, so shared helpers live here.
class ApplicationController < ActionController::API
  include Devise::Controllers::Helpers

  private

  # Minimal user shape returned by /me and the Devise session/registration endpoints.
  def user_json(user)
    { id: user.id, email: user.email, role: user.role, must_change_password: user.must_change_password }
  end
end
