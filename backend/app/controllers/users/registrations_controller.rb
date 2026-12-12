# frozen_string_literal: true

module Users
  # JSON sign-up and account update (password change). JWT on sign-up via devise-jwt.
  class RegistrationsController < Devise::RegistrationsController
    respond_to :json

    # POST /users — create account. Role stays client (User default); :role is not permitted.
    def create
      build_resource(sign_up_params)

      if resource.save
        sign_in(resource_name, resource)
        render json: { data: user_json(resource) }, status: :ok
      else
        render json: { errors: resource.errors.messages }, status: :unprocessable_entity
      end
    end

    # PATCH /users — change password (requires current_password). Any signed-in role.
    # Rotates the user's jti, which revokes every token issued before the change
    # (all other devices are signed out). The caller gets a fresh token in the
    # Authorization header so this browser stays signed in.
    def update
      self.resource = current_user
      unless resource
        return render json: { error: "Not signed in" }, status: :unauthorized
      end

      params_for_update = account_update_params
      if params_for_update[:password].present? && params_for_update[:password] == params_for_update[:current_password]
        return render json: { errors: { password: [ "must be different from your current password" ] } },
                      status: :unprocessable_entity
      end

      # Saved together with the new password; nothing changes if the update fails.
      resource.jti = User.generate_jti
      resource.must_change_password = false

      if resource.update_with_password(params_for_update)
        token, _payload = Warden::JWTAuth::UserEncoder.new.call(resource, resource_name, nil)
        response.set_header("Authorization", "Bearer #{token}")
        render json: { data: user_json(resource) }, status: :ok
      else
        render json: { errors: resource.errors.messages }, status: :unprocessable_entity
      end
    end

    private

    def account_update_params
      params.require(:user).permit(:current_password, :password, :password_confirmation)
    end
  end
end
