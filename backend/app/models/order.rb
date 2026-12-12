# frozen_string_literal: true

# Client purchase intent for an item. Pending orders for the same user share one order_number.
class Order < ApplicationRecord
  include SoftDeletable

  # Fulfillment pipeline statuses (Spanish product copy may mirror these in the UI).
  STATUSES = [
    "pending",
    "payment fulfilled",
    "items purchased",
    "items sent",
    "items received"
  ].freeze

  # Statuses at or after payment; lines in these count toward user.total_spent.
  PAID_STATUSES = (STATUSES - [ "pending" ]).freeze

  belongs_to :user
  belongs_to :item
  belongs_to :coupon_code, optional: true

  before_validation :assign_order_number, on: :create
  after_create :finalize_order_number
  after_create :mark_item_reserved
  after_update_commit :free_item_if_discarded
  before_save :snapshot_paid_amount, if: :will_save_change_to_status?
  after_save :refresh_user_total_spent, if: -> { saved_change_to_paid_amount? || saved_change_to_deleted_at? }

  validates :status, inclusion: { in: STATUSES }
  validates :order_number, presence: true
  validate :no_duplicate_active_order_for_user_item, on: :create

  def to_api_hash(include_item: true, include_user: false)
    h = {
      id: id,
      user_id: user_id,
      item_id: item_id,
      status: status,
      order_number: order_number,
      deleted_at: deleted_at,
      created_at: created_at,
      updated_at: updated_at,
      coupon_code: active_coupon&.to_api_hash,
      line_total: line_total&.to_f,
      paid_amount: paid_amount&.to_f
    }
    h[:item] = item&.to_api_hash if include_item
    h[:user] = { id: user.id, email: user.email } if include_user && user

    h
  end

  # MXN price of this line after its coupon, rounded to cents. nil when the item has no price.
  def line_total
    price = item&.mx_price
    return nil if price.nil?

    discount = active_coupon&.discount || 0
    (price.to_d * (100 - discount) / 100).round(2)
  end

  def paid?
    PAID_STATUSES.include?(status)
  end

  private

  # A soft-deleted coupon no longer discounts or shows on the order.
  def active_coupon
    coupon_code if coupon_code&.kept?
  end

  # Record what the line was charged when it first reaches a paid status, so a
  # later price or coupon change doesn't rewrite history. Moving back to
  # pending clears it (and so removes it from total_spent).
  def snapshot_paid_amount
    if paid?
      self.paid_amount ||= line_total
    else
      self.paid_amount = nil
    end
  end

  def refresh_user_total_spent
    User.recalculate_total_spent!(user_id)
  end

  # Reserve the item the moment an order is placed so it can't be re-reserved.
  # Runs inside the create transaction so it happens under the caller's item lock.
  # Leaves "purchased" untouched; only flips "available" to "reserved".
  def mark_item_reserved
    return unless item&.status == "available"

    item.update_columns(status: "reserved", updated_at: Time.current)
  end

  # When an order is soft-discarded (admin cancels), release the item so someone
  # else can reserve it. Skip when the item was already sold or another kept
  # order still holds it. Mirrors mark_item_reserved (never touches "purchased").
  def free_item_if_discarded
    return unless saved_change_to_deleted_at?
    return if deleted_at.nil? # only on discard, not restore
    return unless item&.status == "reserved"
    return if item.orders.kept.exists?

    item.update_columns(status: "available", updated_at: Time.current)
  end

  def no_duplicate_active_order_for_user_item
    return if user_id.blank? || item_id.blank?

    scope = self.class.kept.where(user_id: user_id, item_id: item_id)
    scope = scope.where.not(id: id) if id.present?
    if scope.exists?
      errors.add(:base, "You already have an order for this item")
    end
  end

  # TMP-* placeholder until after_create; then replaced with ORD-{date}-{user_id}-{id}.
  # Reuses an existing pending order_number so one checkout groups multiple line items.
  # A line joining a group that already has a coupon gets the same coupon.
  def assign_order_number
    return if order_number.present?

    shared = existing_pending_order_for_user
    if shared && !shared.order_number.start_with?("TMP-")
      self.order_number = shared.order_number
      self.coupon_code ||= shared.coupon_code
      return
    end

    loop do
      candidate = "TMP-#{SecureRandom.alphanumeric(16)}"
      next if self.class.unscoped.exists?(order_number: candidate)

      self.order_number = candidate
      break
    end
  end

  def finalize_order_number
    return unless order_number&.start_with?("TMP-")

    update_column(:order_number, computed_order_number)
  end

  def existing_pending_order_for_user
    return if user_id.blank?

    scope = self.class.kept.where(user_id: user_id, status: "pending")
    scope = scope.where.not(id: id) if id.present?
    scope.order(:created_at).first
  end

  def computed_order_number
    "ORD-#{order_date_segment}-#{user_id}-#{id}"
  end

  # ddmmyy from the item's sale start (or sale/item created_at fallback).
  def order_date_segment
    date =
      if item&.sale
        s = item.sale
        if s.start_time.present?
          s.start_time.in_time_zone.to_date
        else
          s.created_at.in_time_zone.to_date
        end
      else
        created_at.in_time_zone.to_date
      end
    date.strftime("%d%m%y")
  end
end
