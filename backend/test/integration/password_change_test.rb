# frozen_string_literal: true

require "test_helper"

class PasswordChangeTest < ActionDispatch::IntegrationTest
  setup do
    @admin = create_user(role: "admin")
  end

  def change_password(headers, current:, new_password:)
    patch "/users", params: {
      user: { current_password: current, password: new_password, password_confirmation: new_password }
    }.to_json, headers: headers
  end

  def bearer_from_response
    response.headers["Authorization"]
  end

  test "changing password signs out other sessions but keeps the caller signed in" do
    user = create_user
    other_device = auth_headers(user)
    this_device = auth_headers(user)

    change_password(this_device, current: "password123", new_password: "brand-new-pass")
    assert_response :ok
    new_token = bearer_from_response
    assert_match(/\ABearer /, new_token)

    get "/me", headers: other_device
    assert_response :unauthorized

    get "/me", headers: this_device.merge("Authorization" => new_token)
    assert_response :ok
  end

  test "wrong current password changes nothing and keeps sessions" do
    user = create_user
    headers = auth_headers(user)
    jti = user.jti

    change_password(headers, current: "wrong", new_password: "brand-new-pass")
    assert_response :unprocessable_entity
    assert_equal jti, user.reload.jti

    get "/me", headers: headers
    assert_response :ok
  end

  test "new password must differ from the current one" do
    user = create_user
    change_password(auth_headers(user), current: "password123", new_password: "password123")
    assert_response :unprocessable_entity
  end

  test "admin-created accounts must change the default password before using the API" do
    post "/v1/accounts", params: { account: { email: "new@example.com", role: "client" } }.to_json,
                         headers: auth_headers(@admin)
    assert_response :created
    user = User.find_by!(email: "new@example.com")
    assert user.must_change_password?

    post "/users/sign_in", params: { user: { email: "new@example.com", password: "password" } }.to_json,
                           headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    assert_response :ok
    assert json_body.dig("data", "must_change_password")
    headers = { "Accept" => "application/json", "Content-Type" => "application/json",
                "Authorization" => bearer_from_response }

    get "/v1/orders", headers: headers
    assert_response :forbidden
    assert_equal "password_change_required", json_body["error"]

    get "/v1/nav_context", headers: headers
    assert_response :ok
    assert json_body.dig("data", "must_change_password")

    change_password(headers, current: "password", new_password: "my-own-password")
    assert_response :ok
    assert_not user.reload.must_change_password?

    get "/v1/orders", headers: headers.merge("Authorization" => bearer_from_response)
    assert_response :ok
  end

  test "flag_default_passwords task flags only accounts using the default password" do
    still_default = User.create!(email: "default@example.com", password: "password")
    changed = create_user

    Rails.application.load_tasks unless Rake::Task.task_defined?("users:flag_default_passwords")
    assert_output(/Flagged 1 account/) { Rake::Task["users:flag_default_passwords"].execute }

    assert still_default.reload.must_change_password?
    assert_not changed.reload.must_change_password?
  end
end
