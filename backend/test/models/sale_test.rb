# frozen_string_literal: true

require "test_helper"

class SaleTest < ActiveSupport::TestCase
  test "the shop is found by its flag, not its name" do
    shop = Sale.create!(name: "Tienda Permanente", shop: true)

    assert_equal shop, Sale.shop
    assert shop.shop?
  end

  test "a drop named Shop is just a timed drop" do
    drop = Sale.create!(name: Sale::SHOP_NAME, start_time: Time.current, duration: 1.0)

    assert_not drop.shop?
    assert_includes Sale.timed_drops, drop
    assert_raises(ActiveRecord::RecordNotFound) { Sale.shop }
  end

  test "the shop is excluded from timed drops" do
    shop = Sale.create!(name: Sale::SHOP_NAME, shop: true)

    assert_not_includes Sale.timed_drops, shop
  end

  test "only one kept shop can exist" do
    Sale.create!(name: Sale::SHOP_NAME, shop: true)

    assert_raises(ActiveRecord::RecordNotUnique) { Sale.create!(name: "Another", shop: true) }
  end

  test "the shop cannot be deleted" do
    shop = Sale.create!(name: Sale::SHOP_NAME, shop: true)

    error = assert_raises(ActiveRecord::RecordInvalid) { shop.soft_discard! }
    assert_includes error.record.errors.full_messages, "The shop can't be deleted"
    assert shop.reload.kept?
  end

  test "new items default to available" do
    assert_equal "available", Item.new.status
  end
end
