# frozen_string_literal: true

# Fills in an uploaded item's name, brand and description from its photo.
# Enqueued once per item by V1::ItemsController#create (ai_status "pending").
class ItemMetadataJob < ApplicationJob
  queue_as :default

  # Transient API problems: retry with growing waits (after the SDK's own
  # retries), then give up and mark the item so an admin can fill it in.
  retry_on Anthropic::Errors::RateLimitError,
           Anthropic::Errors::InternalServerError,
           Anthropic::Errors::APIConnectionError,
           wait: :polynomially_longer, attempts: 5 do |job, error|
    job.mark_failed(job.arguments.first, "Claude is unavailable right now (#{error.class.name.demodulize})")
  end

  discard_on ActiveRecord::RecordNotFound

  def perform(item_id)
    item = Item.kept.find(item_id)
    return unless item.ai_status == "pending"

    image_url = item.image_urls.first
    return mark_failed(item_id, "Item has no photo") if image_url.blank?

    metadata = Ai::ItemMetadataExtractor.new.call(image_url)
    item.update!(
      name: presence(metadata.name),
      brand: presence(metadata.brand),
      description: presence(metadata.description),
      ai_status: metadata.error ? "failed" : "done",
      ai_error: metadata.error ? (metadata.error_message.presence || "Photo could not be read") : nil
    )
  rescue Ai::ItemMetadataExtractor::Error => e
    mark_failed(item_id, e.message)
  rescue Anthropic::Errors::APIStatusError => e
    # Retryable statuses are handled by retry_on above; anything else
    # (bad request, auth, billing) won't succeed on retry.
    raise if e.is_a?(Anthropic::Errors::RateLimitError) || e.is_a?(Anthropic::Errors::InternalServerError)

    mark_failed(item_id, "Claude rejected the request (#{e.status})")
  end

  def mark_failed(item_id, message)
    Item.where(id: item_id, ai_status: "pending").update_all(ai_status: "failed", ai_error: message, updated_at: Time.current)
  end

  private

  # The model answers "N/A" for unknown fields; store those as blank so the
  # admin sees an empty field to fill in.
  def presence(value)
    value = value.to_s.strip
    value.casecmp?("N/A") ? nil : value.presence
  end
end
