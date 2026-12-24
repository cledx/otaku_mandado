# Shared setup for backend model and integration tests.
ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "devise/jwt/test_helpers"
require_relative "support_fake_anthropic"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    def with_stubbed_jpy_to_mxn(convert_yen_impl)
      singleton = class << Currency::JpyToMxnConverter; self; end
      original = singleton.instance_method(:convert_yen)
      singleton.define_method(:convert_yen, convert_yen_impl)
      yield
    ensure
      singleton.define_method(:convert_yen, original)
    end
  end
end

module ActionDispatch
  class IntegrationTest
    # JSON + Bearer JWT headers for the given user, as the SPA sends them.
    def auth_headers(user)
      headers = { "Accept" => "application/json", "Content-Type" => "application/json" }
      Devise::JWT::TestHelpers.auth_headers(headers, user)
    end

    def create_user(role: "client", email: "#{role}-#{SecureRandom.hex(4)}@example.com")
      User.create!(email: email, password: "password123", role: role)
    end

    def json_body
      JSON.parse(response.body)
    end
  end
end
