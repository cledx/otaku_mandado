# frozen_string_literal: true

require "test_helper"

class OrdersTest < ActionDispatch::IntegrationTest
  setup do
    @client = create_user(role: "client")
    @other_client = create_user(role: "client")
    @admin = create_user(role: "admin")
    @live_sale = Sale.create!(name: "Live Drop", start_time: 1.hour.ago, duration: 3.0)
    @item = @live_sale.items.create!(name: "Figure", status: "available", image: [], mx_price: 500)
  end

  def reserve(item, as:)
    post "/v1/orders", params: { order: { item_id: item.id } }.to_json, headers: auth_headers(as)
  end

  test "client reserves an available item in a live sale" do
    reserve(@item, as: @client)

    assert_response :created
    assert_equal "reserved", @item.reload.status
    assert_equal 1, @client.orders.kept.count
  end

  test "a second client cannot reserve an item that is already reserved" do
    reserve(@item, as: @client)
    assert_response :created

    reserve(@item, as: @other_client)
    assert_response :unprocessable_entity
    assert_includes json_body["errors"], "This item is not available to reserve"
    assert_equal 0, @other_client.orders.count
  end

  test "client cannot reserve a purchased item" do
    @item.update_columns(status: "purchased")

    reserve(@item, as: @client)
    assert_response :unprocessable_entity
  end

  test "client cannot reserve an item in a sale that has not started" do
    future = Sale.create!(name: "Future Drop", start_time: 1.day.from_now, duration: 3.0)
    item = future.items.create!(name: "Figure", status: "available", image: [])

    reserve(item, as: @client)
    assert_response :unprocessable_entity
    assert_equal "available", item.reload.status
  end

  test "client cannot reserve an item in a sale that has ended" do
    reserve(items(:one), as: @client) # fixture sale ran in May 2026
    assert_response :unprocessable_entity
  end

  test "client can reserve a shop item" do
    shop = Sale.create!(name: Sale::SHOP_NAME, shop: true)
    item = shop.items.create!(name: "Figure", status: "available", image: [])

    reserve(item, as: @client)
    assert_response :created
  end

  test "client cannot change their own order status" do
    reserve(@item, as: @client)
    order = @client.orders.last

    assert_no_difference -> { @client.reload.total_spent } do
      patch "/v1/orders/#{order.id}", params: { order: { status: "payment fulfilled" } }.to_json,
                                      headers: auth_headers(@client)
    end
    assert_response :forbidden
    assert_equal "pending", order.reload.status
  end

  test "admin changes order status and credits total_spent" do
    reserve(@item, as: @client)
    order = @client.orders.last

    patch "/v1/orders/#{order.id}", params: { order: { status: "payment fulfilled" } }.to_json,
                                    headers: auth_headers(@admin)
    assert_response :ok
    assert_equal "payment fulfilled", order.reload.status
    assert_equal 500.0, @client.reload.total_spent
  end

  test "client can cancel their own order, which frees the item" do
    reserve(@item, as: @client)
    order = @client.orders.last

    delete "/v1/orders/#{order.id}", headers: auth_headers(@client)
    assert_response :ok
    assert_equal "available", @item.reload.status
  end

  test "client cannot cancel an order once it is paid" do
    reserve(@item, as: @client)
    order = @client.orders.last
    order.update!(status: "payment fulfilled")

    delete "/v1/orders/#{order.id}", headers: auth_headers(@client)
    assert_response :unprocessable_entity
    assert_includes json_body["errors"], "Only pending orders can be cancelled"
    assert order.reload.kept?
    assert_equal "reserved", @item.reload.status
    assert_equal BigDecimal("500"), @client.reload.total_spent
  end

  test "admin can cancel a paid order" do
    reserve(@item, as: @client)
    order = @client.orders.last
    order.update!(status: "items sent")

    delete "/v1/orders/#{order.id}", headers: auth_headers(@admin)
    assert_response :ok
    assert order.reload.discarded?
    assert_equal 0, @client.reload.total_spent
  end

  test "client cannot see or cancel another client's order" do
    reserve(@item, as: @client)
    order = @client.orders.last

    delete "/v1/orders/#{order.id}", headers: auth_headers(@other_client)
    assert_response :not_found
    assert order.reload.kept?
  end

  test "client applies a valid coupon once" do
    reserve(@item, as: @client)
    order_number = @client.orders.last.order_number

    post "/v1/orders/apply_coupon", params: { order_number: order_number, code: "save10" }.to_json,
                                    headers: auth_headers(@client)
    assert_response :ok
    assert_equal coupon_codes(:one), @client.orders.last.coupon_code

    post "/v1/orders/apply_coupon", params: { order_number: order_number, code: "SAVE20" }.to_json,
                                    headers: auth_headers(@client)
    assert_response :unprocessable_entity
  end

  test "coupon cannot be applied once the order is paid" do
    reserve(@item, as: @client)
    order = @client.orders.last
    order.update!(status: "payment fulfilled")

    post "/v1/orders/apply_coupon", params: { order_number: order.order_number, code: "SAVE10" }.to_json,
                                    headers: auth_headers(@client)
    assert_response :unprocessable_entity
    assert_includes json_body["errors"], "Coupons can only be applied before payment"
    assert_nil order.reload.coupon_code
  end

  test "orders and items serialize money as JSON numbers" do
    reserve(@item, as: @client)

    get "/v1/orders", headers: auth_headers(@client)
    line = json_body["data"].first
    assert_equal 500.0, line["line_total"]
    assert_equal 500.0, line.dig("item", "mx_price")
  end

  test "expired coupon is rejected" do
    coupon_codes(:two).update!(expiry: 1.day.ago)
    reserve(@item, as: @client)

    post "/v1/orders/apply_coupon",
         params: { order_number: @client.orders.last.order_number, code: "SAVE20" }.to_json,
         headers: auth_headers(@client)
    assert_response :unprocessable_entity
    assert_includes json_body["errors"], "This coupon code has expired"
  end
end
