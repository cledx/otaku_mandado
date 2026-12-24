# frozen_string_literal: true

module V1
  # Nested under /v1/sales/:sale_id/items. create saves one item per uploaded photo
  # and queues ItemMetadataJob to fill in its details in the background.
  # Admin only; the public item view is served by ItemPagesController.
  class ItemsController < BaseController
    before_action :require_admin!
    before_action :set_sale
    before_action :set_item, only: %i[show edit update destroy duplicate move_to_shop]

    def show
      render json: { data: @item.to_api_hash }
    end

    def edit
      render json: { data: @item.to_api_hash }
    end

    MAX_UPLOAD = 50

    # POST body: { "public_ids": ["folder/asset", ...] } — Cloudinary public_ids only (no URLs).
    # Responds right away with the new items (ai_status "pending"); their name,
    # brand and description arrive when ItemMetadataJob finishes.
    def create
      public_ids = upload_public_ids
      if public_ids.empty?
        return render json: { errors: [ "Upload at least one photo" ] }, status: :unprocessable_entity
      end
      if public_ids.size > MAX_UPLOAD
        return render json: { errors: [ "Upload at most #{MAX_UPLOAD} photos at a time" ] },
                      status: :unprocessable_entity
      end

      items = Item.transaction do
        public_ids.map do |public_id|
          @sale.items.create!(status: "available", image: [ public_id ], ai_status: "pending")
        end
      end
      items.each { |item| ItemMetadataJob.perform_later(item.id) }

      render json: { data: items.map(&:to_api_hash) }, status: :created
    rescue ActiveRecord::RecordInvalid => e
      render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
    end

    def update
      if @item.update(item_params)
        render json: { data: @item.to_api_hash }
      else
        render json: { errors: @item.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def destroy
      @item.soft_discard!
      render json: { data: @item.reload.to_api_hash }
    end

    # POST — clone listing fields; new item is always status "available".
    def duplicate
      copy = @item.duplicate_as_available!
      render json: { data: copy.to_api_hash }, status: :created
    rescue ActiveRecord::RecordInvalid => e
      render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
    end

    # POST — reassign item from a drop sale onto the permanent Shop catalog.
    def move_to_shop
      @item.move_to_shop!
      render json: { data: @item.to_api_hash }
    rescue Item::AlreadyInShopError => e
      render json: { errors: [ e.message ] }, status: :unprocessable_entity
    rescue ActiveRecord::RecordInvalid => e
      render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
    rescue ActiveRecord::RecordNotFound
      render json: { errors: [ "Shop catalog not found" ] }, status: :unprocessable_entity
    end

    private

    def set_sale
      @sale = Sale.kept.find(params[:sale_id])
    end

    def set_item
      @item = @sale.items.kept.find(params[:id])
    end

    def upload_public_ids
      permitted = params.permit(public_ids: [])
      Array(permitted[:public_ids]).filter_map { |id| id.to_s.strip.presence }.uniq
    end

    def item_params
      params.require(:item).permit(
        :name,
        :brand,
        :description,
        :price,
        :status,
        image: []
      )
    end
  end
end
