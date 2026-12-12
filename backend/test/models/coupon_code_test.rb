# frozen_string_literal: true

require "test_helper"

class CouponCodeTest < ActiveSupport::TestCase
  test "normalizes code to stripped uppercase" do
    coupon = CouponCode.create!(code: "  summer  ", discount: 15, expiry: 1.month.from_now)
    assert_equal "SUMMER", coupon.code
  end

  test "code is unique regardless of case" do
    duplicate = CouponCode.new(code: "save10", discount: 5, expiry: 1.month.from_now)
    assert_not duplicate.valid?
    assert duplicate.errors[:code].any?
  end

  test "discount must be a whole percent from 1 to 100" do
    [ 0, 101, 12.5 ].each do |bad|
      coupon = CouponCode.new(code: "X#{bad}", discount: bad, expiry: 1.month.from_now)
      assert_not coupon.valid?, "discount #{bad} should be invalid"
    end
    assert CouponCode.new(code: "FULL", discount: 100, expiry: 1.month.from_now).valid?
  end

  test "expiry is required" do
    assert_not CouponCode.new(code: "NOEXP", discount: 10).valid?
  end
end
