# frozen_string_literal: true

require "test_helper"

# Admin-only endpoints must refuse signed-in clients, not just hide links in the SPA.
class AdminAuthorizationTest < ActionDispatch::IntegrationTest
  setup do
    @client = create_user(role: "client")
    @admin = create_user(role: "admin")
    @sale = sales(:one)
    @item = items(:one)
  end

  CLIENT_FORBIDDEN = [
    [ :get, -> { "/v1/sales/#{@sale.id}" }, nil ],
    [ :post, -> { "/v1/sales" }, { sale: { name: "Hacked", start_time: Time.current, duration: 1 } } ],
    [ :patch, -> { "/v1/sales/#{@sale.id}" }, { sale: { name: "Hacked" } } ],
    [ :delete, -> { "/v1/sales/#{@sale.id}" }, nil ],
    [ :get, -> { "/v1/sales/#{@sale.id}/items/#{@item.id}" }, nil ],
    [ :post, -> { "/v1/sales/#{@sale.id}/items" }, { public_ids: [ "x/y" ] } ],
    [ :patch, -> { "/v1/sales/#{@sale.id}/items/#{@item.id}" }, { item: { status: "purchased" } } ],
    [ :delete, -> { "/v1/sales/#{@sale.id}/items/#{@item.id}" }, nil ],
    [ :post, -> { "/v1/sales/#{@sale.id}/items/#{@item.id}/duplicate" }, nil ],
    [ :post, -> { "/v1/sales/#{@sale.id}/items/#{@item.id}/move_to_shop" }, nil ],
    [ :get, -> { "/v1/accounts" }, nil ],
    [ :post, -> { "/v1/accounts" }, { account: { email: "x@example.com", role: "admin" } } ],
    [ :get, -> { "/v1/coupon_codes" }, nil ],
    [ :post, -> { "/v1/coupon_codes" }, { coupon_code: { code: "FREE", discount: 100, expiry: 1.year.from_now } } ]
  ].freeze

  CLIENT_FORBIDDEN.each do |verb, path, body|
    test "client gets 403 on #{verb.upcase} #{path.source_location.last}" do
      url = instance_exec(&path)
      send(verb, url, params: body&.to_json, headers: auth_headers(@client))
      assert_response :forbidden, "#{verb.upcase} #{url}"
    end
  end

  test "client cannot change sale or item data" do
    patch "/v1/sales/#{@sale.id}", params: { sale: { name: "Hacked" } }.to_json, headers: auth_headers(@client)
    patch "/v1/sales/#{@sale.id}/items/#{@item.id}", params: { item: { status: "purchased" } }.to_json,
                                                    headers: auth_headers(@client)

    assert_equal "Fixture Sale", @sale.reload.name
    assert_equal "available", @item.reload.status
  end

  test "admin can still use sale, item, account and coupon endpoints" do
    get "/v1/sales/#{@sale.id}", headers: auth_headers(@admin)
    assert_response :ok

    patch "/v1/sales/#{@sale.id}/items/#{@item.id}", params: { item: { status: "purchased" } }.to_json,
                                                    headers: auth_headers(@admin)
    assert_response :ok
    assert_equal "purchased", @item.reload.status

    get "/v1/accounts", headers: auth_headers(@admin)
    assert_response :ok

    get "/v1/coupon_codes", headers: auth_headers(@admin)
    assert_response :ok
  end

  test "admin cannot delete the shop" do
    shop = Sale.create!(name: Sale::SHOP_NAME, shop: true)

    delete "/v1/sales/#{shop.id}", headers: auth_headers(@admin)
    assert_response :unprocessable_entity
    assert shop.reload.kept?
  end

  test "sale create ignores a shop flag in params" do
    post "/v1/sales", params: { sale: { name: "Sneaky", shop: true, start_time: Time.current, duration: 1 } }.to_json,
                      headers: auth_headers(@admin)
    assert_response :created
    assert_not Sale.find(json_body.dig("data", "id")).shop?
  end

  test "requests without a token get 401" do
    get "/v1/sales/#{@sale.id}", headers: { "Accept" => "application/json" }
    assert_response :unauthorized
  end
end
