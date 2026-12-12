# frozen_string_literal: true

require "test_helper"

class OrderTest < ActiveSupport::TestCase
  setup do
    @sale = Sale.create!(name: "Spend Tracker Sale", start_time: Time.current, duration: 1.0)
    @user = User.create!(email: "spender@example.com", password: "password", role: "client")
  end

  test "crediting user.total_spent when an order flips to payment fulfilled" do
    item = build_item(mx_price: 250.0)
    order = @user.orders.create!(item: item, status: "pending")

    assert_difference -> { @user.reload.total_spent }, 250.0 do
      order.update!(status: "payment fulfilled")
    end
  end

  test "does not credit when status changes between non-fulfilled states" do
    item = build_item(mx_price: 250.0)
    order = @user.orders.create!(item: item, status: "pending")
    order.update!(status: "payment fulfilled") # initial credit
    @user.reload

    assert_no_difference -> { @user.reload.total_spent } do
      order.update!(status: "items purchased")
    end
  end

  test "is a no-op when the item has no mx_price" do
    item = build_item(mx_price: nil)
    order = @user.orders.create!(item: item, status: "pending")

    assert_no_difference -> { @user.reload.total_spent } do
      order.update!(status: "payment fulfilled")
    end
  end

  test "total_spent uses the coupon-discounted price" do
    order = @user.orders.create!(item: build_item(mx_price: 250.0), coupon_code: coupon_codes(:one))

    order.update!(status: "payment fulfilled")

    assert_equal BigDecimal("225"), @user.reload.total_spent
    assert_equal BigDecimal("225"), order.reload.paid_amount
  end

  test "re-marking a line as paid does not credit it twice" do
    order = @user.orders.create!(item: build_item(mx_price: 250.0))

    order.update!(status: "payment fulfilled")
    order.update!(status: "items purchased")
    order.update!(status: "payment fulfilled")

    assert_equal BigDecimal("250"), @user.reload.total_spent
  end

  test "moving a paid line back to pending removes it from total_spent" do
    order = @user.orders.create!(item: build_item(mx_price: 250.0))
    order.update!(status: "payment fulfilled")

    order.update!(status: "pending")

    assert_equal 0, @user.reload.total_spent
    assert_nil order.reload.paid_amount
  end

  test "cancelling a paid line removes it from total_spent" do
    keep = @user.orders.create!(item: build_item(mx_price: 100.0))
    cancel = @user.orders.create!(item: build_item(mx_price: 250.0))
    [ keep, cancel ].each { |o| o.update!(status: "payment fulfilled") }

    cancel.soft_discard!

    assert_equal BigDecimal("100"), @user.reload.total_spent
  end

  test "changing an item price after payment does not change total_spent" do
    item = build_item(mx_price: 250.0)
    order = @user.orders.create!(item: item)
    order.update!(status: "payment fulfilled")

    item.update_columns(mx_price: 900)
    order.reload.update!(status: "items sent")

    assert_equal BigDecimal("250"), @user.reload.total_spent
  end

  test "line_total rounds the discount to cents" do
    order = @user.orders.create!(item: build_item(mx_price: 255.0), coupon_code: coupon_codes(:one))

    assert_equal BigDecimal("229.5"), order.line_total
  end

  test "a soft-deleted coupon no longer discounts the line" do
    order = @user.orders.create!(item: build_item(mx_price: 250.0), coupon_code: coupon_codes(:one))
    coupon_codes(:one).soft_discard!

    assert_equal BigDecimal("250"), order.reload.line_total
  end

  test "a line added to a pending order inherits the order's coupon" do
    first = @user.orders.create!(item: build_item(mx_price: 100.0))
    first.update!(coupon_code: coupon_codes(:one))

    second = @user.orders.create!(item: build_item(mx_price: 200.0))

    assert_equal first.order_number, second.order_number
    assert_equal coupon_codes(:one), second.coupon_code
    assert_equal BigDecimal("180"), second.line_total
  end

  private

  def build_item(mx_price:)
    @sale.items.create!(
      name: "Figure",
      status: "available",
      image: [],
      mx_price: mx_price
    )
  end
end
