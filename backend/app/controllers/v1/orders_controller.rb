# frozen_string_literal: true

module V1
  # Clients see/cancel only their own orders; admins act on every user's orders
  # and are the only ones who can change fulfillment status.
  class OrdersController < BaseController
    before_action :require_admin!, only: :update
    before_action :set_order, only: %i[show edit update destroy]

    # Admins see every user's orders (View Orders page); clients see only their own.
    def index
      include_user = admin?
      scope =
        if include_user
          Order.kept.includes(:item, :user, :coupon_code).order(created_at: :desc)
        else
          current_user.orders.kept.includes(:item, :coupon_code).order(created_at: :desc)
        end

      render json: {
        data: scope.map { |o| o.to_api_hash(include_item: true, include_user: include_user) }
      }
    end

    def show
      render json: { data: @order.to_api_hash(include_item: true) }
    end

    def new
      order = Order.new(user: current_user, status: "pending")
      render json: { data: order.to_api_hash(include_item: false) }
    end

    def edit
      render json: { data: @order.to_api_hash(include_item: true) }
    end

    # Reserves an item. The row lock serializes concurrent reservations of the
    # same item: the second request waits, reloads the now-"reserved" item and
    # is rejected by reservable_by?.
    def create
      item = Item.kept.find(order_create_params[:item_id])
      @order = current_user.orders.build(item: item)

      saved = Item.transaction do
        item.lock!
        if item.reservable_by?(user: current_user)
          @order.save
        else
          @order.errors.add(:base, "This item is not available to reserve")
          false
        end
      end

      if saved
        render json: { data: @order.to_api_hash(include_item: true) }, status: :created
      else
        render json: { errors: @order.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def update
      if @order.update(order_update_params)
        render json: { data: @order.to_api_hash(include_item: true, include_user: true) }
      else
        render json: { errors: @order.errors.full_messages }, status: :unprocessable_entity
      end
    end

    # Clients may only cancel lines that are still pending; once an admin moves
    # an order into payment/fulfillment, only an admin can cancel it.
    def destroy
      if !admin? && @order.status != "pending"
        return render json: { errors: [ "Only pending orders can be cancelled" ] }, status: :unprocessable_entity
      end

      @order.soft_discard!
      render json: { data: @order.reload.to_api_hash(include_item: true) }
    end

    # Client-only: attach a coupon to every kept line for the given order_number.
    # Rejects if the order is past pending (already paid), a coupon is already
    # present, the code is unknown, or it has expired.
    def apply_coupon
      if admin?
        return render json: { error: "forbidden" }, status: :forbidden
      end

      order_number = params[:order_number].to_s.strip
      code = params[:code].to_s.strip.upcase
      if order_number.blank? || code.blank?
        return render json: { errors: [ "Order number and coupon code are required" ] },
                      status: :unprocessable_entity
      end

      lines = current_user.orders.kept.where(order_number: order_number).includes(:coupon_code, :item)
      if lines.empty?
        return render json: { error: "not_found" }, status: :not_found
      end

      unless lines.all? { |line| line.status == "pending" }
        return render json: { errors: [ "Coupons can only be applied before payment" ] },
                      status: :unprocessable_entity
      end

      if lines.any? { |line| line.coupon_code_id.present? }
        return render json: { errors: [ "A coupon code has already been applied to this order" ] },
                      status: :unprocessable_entity
      end

      coupon = CouponCode.kept.find_by(code: code)
      unless coupon
        return render json: { errors: [ "Invalid coupon code" ] }, status: :unprocessable_entity
      end

      if coupon.expiry.present? && coupon.expiry < Time.current
        return render json: { errors: [ "This coupon code has expired" ] }, status: :unprocessable_entity
      end

      Order.transaction do
        lines.find_each { |line| line.update!(coupon_code: coupon) }
      end

      updated = current_user.orders.kept
                            .where(order_number: order_number)
                            .includes(:item, :coupon_code)
                            .order(created_at: :desc)

      render json: {
        data: updated.map { |o| o.to_api_hash(include_item: true) }
      }
    end

    private

    def set_order
      scope = admin? ? Order.kept : current_user.orders.kept
      @order = scope.includes(:coupon_code).find(params[:id])
    end

    def order_create_params
      params.require(:order).permit(:item_id)
    end

    def order_update_params
      params.require(:order).permit(:status)
    end
  end
end
