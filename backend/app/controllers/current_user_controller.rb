# frozen_string_literal: true

# GET /me — lightweight session check for the SPA.
class CurrentUserController < ApplicationController
  before_action :authenticate_user!

  def show
    render json: { data: user_json(current_user) }, status: :ok
  end
end
