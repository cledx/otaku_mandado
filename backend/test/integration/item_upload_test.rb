# frozen_string_literal: true

require "test_helper"

class ItemUploadTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @admin = create_user(role: "admin")
    @sale = sales(:one)
  end

  def upload(public_ids)
    post "/v1/sales/#{@sale.id}/items", params: { public_ids: }.to_json, headers: auth_headers(@admin)
  end

  test "creates pending items right away and queues one analysis job per photo" do
    assert_enqueued_jobs 2, only: ItemMetadataJob do
      upload([ "uploads/a", "uploads/b", "uploads/a" ])
    end

    assert_response :created
    data = json_body["data"]
    assert_equal 2, data.size, "duplicate public ids are ignored"
    assert(data.all? { |item| item["ai_status"] == "pending" && item["status"] == "available" })
  end

  test "rejects an empty upload and oversized batches" do
    upload([])
    assert_response :unprocessable_entity

    upload(Array.new(V1::ItemsController::MAX_UPLOAD + 1) { |i| "uploads/#{i}" })
    assert_response :unprocessable_entity
    assert_no_enqueued_jobs
  end

  test "public sale page hides items still being analyzed; the admin view shows them" do
    upload([ "uploads/a" ])
    pending_id = json_body.dig("data", 0, "id")

    get "/v1/sale_pages/#{@sale.id}"
    public_ids = json_body.dig("data", "sale", "items").map { |item| item["id"] }
    assert_not_includes public_ids, pending_id

    get "/v1/sales/#{@sale.id}", headers: auth_headers(@admin)
    admin_ids = json_body.dig("data", "items").map { |item| item["id"] }
    assert_includes admin_ids, pending_id
  end
end
