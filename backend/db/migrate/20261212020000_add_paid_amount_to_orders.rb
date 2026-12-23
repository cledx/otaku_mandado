# frozen_string_literal: true

# paid_amount is what a line was charged (MXN, after its coupon) once it reaches
# a paid status. users.total_spent becomes the sum of paid_amount over kept
# orders, replacing the old running increment that ignored coupons, re-credited
# on repeat transitions and never went down.
class AddPaidAmountToOrders < ActiveRecord::Migration[8.1]
  PAID_STATUSES = [ "payment fulfilled", "items purchased", "items sent", "items received" ].freeze

  def up
    add_column :orders, :paid_amount, :decimal, precision: 12, scale: 2
    backfill
  end

  def down
    remove_column :orders, :paid_amount
  end

  private

  def backfill
    statuses = PAID_STATUSES.map { |s| connection.quote(s) }.join(", ")
    execute <<~SQL
      UPDATE orders
      SET paid_amount = ROUND(
        items.mx_price * (100 - COALESCE(
          (SELECT discount FROM coupon_codes
           WHERE coupon_codes.id = orders.coupon_code_id AND coupon_codes.deleted_at IS NULL), 0
        )) / 100.0, 2)
      FROM items
      WHERE items.id = orders.item_id AND orders.status IN (#{statuses})
    SQL

    execute <<~SQL
      UPDATE users
      SET total_spent = (
        SELECT COALESCE(SUM(paid_amount), 0) FROM orders
        WHERE orders.user_id = users.id AND orders.deleted_at IS NULL
      )
    SQL
  end
end
