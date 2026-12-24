# frozen_string_literal: true

require "test_helper"

class ItemMetadataJobTest < ActiveJob::TestCase
  setup do
    @sale = sales(:one)
    @item = @sale.items.create!(status: "available", image: [ "uploads/photo1" ], ai_status: "pending")
  end

  teardown { Ai::ItemMetadataExtractor.client = nil }

  def with_client(*replies)
    client = FakeAnthropicClient.new(*replies)
    Ai::ItemMetadataExtractor.client = client
    client
  end

  test "fills in the item and marks it done" do
    with_client(FakeAnthropicClient.metadata(brand: "N/A"))

    ItemMetadataJob.perform_now(@item.id)

    @item.reload
    assert_equal "done", @item.ai_status
    assert_equal "Nendoroid Miku", @item.name
    assert_nil @item.brand, "N/A becomes blank"
    assert_equal "Figura coleccionable de Hatsune Miku.", @item.description
    assert_nil @item.ai_error
  end

  test "marks the item failed when the photo shows no product" do
    with_client(FakeAnthropicClient.metadata(name: "N/A", error: true, error_message: "Photo is blurry"))

    ItemMetadataJob.perform_now(@item.id)

    assert_equal [ "failed", "Photo is blurry" ], @item.reload.values_at(:ai_status, :ai_error)
  end

  test "marks the item failed on a refusal without retrying" do
    refusal = FakeAnthropicClient::Message.new(stop_reason: :refusal, parsed_output: nil)
    with_client(refusal)

    assert_no_enqueued_jobs { ItemMetadataJob.perform_now(@item.id) }
    assert_equal "failed", @item.reload.ai_status
    assert_match "declined", @item.ai_error
  end

  test "retries later on a rate limit" do
    with_client(FakeAnthropicClient.status_error(Anthropic::Errors::RateLimitError, 429))

    assert_enqueued_with(job: ItemMetadataJob, args: [ @item.id ]) { ItemMetadataJob.perform_now(@item.id) }
    assert_equal "pending", @item.reload.ai_status
  end

  test "gives up after repeated overloads and marks the item failed" do
    overloaded = Array.new(5) { FakeAnthropicClient.status_error(Anthropic::Errors::OverloadedError, 529) }
    with_client(*overloaded)

    perform_enqueued_jobs { ItemMetadataJob.perform_later(@item.id) }

    assert_equal "failed", @item.reload.ai_status
    assert_match "unavailable", @item.ai_error
  end

  test "does not retry a request Claude rejects" do
    with_client(FakeAnthropicClient.status_error(Anthropic::Errors::BadRequestError, 400))

    assert_no_enqueued_jobs { ItemMetadataJob.perform_now(@item.id) }
    assert_equal [ "failed", "Claude rejected the request (400)" ], @item.reload.values_at(:ai_status, :ai_error)
  end

  test "skips items that are no longer pending or were deleted" do
    client = with_client
    @item.update!(ai_status: "done", name: "Edited by admin")
    ItemMetadataJob.perform_now(@item.id)

    @item.soft_discard!
    ItemMetadataJob.perform_now(@item.id)

    assert_empty client.requests
    assert_equal "Edited by admin", @item.reload.name
  end
end
