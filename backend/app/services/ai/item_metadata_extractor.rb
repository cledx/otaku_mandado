# frozen_string_literal: true

module Ai
  # Reads one item photo with Claude and returns its name, brand and a Spanish
  # listing description. Each call is a single, independent request (no shared
  # conversation), so photos never see each other and cost stays per-image.
  class ItemMetadataExtractor
    MODEL = "claude-haiku-5-5"
    # Thinking is on by default on Haiku 5.5 and counts toward max_tokens.
    MAX_TOKENS = 4096

    # Raised when the photo can't be turned into metadata (refusal, cut-off or
    # malformed reply). Not worth retrying with the same input.
    class Error < StandardError; end

    class Metadata < Anthropic::BaseModel
      required :name, String,
               doc: "Product name as it should appear in the listing, or \"N/A\" if it can't be identified"
      required :brand, String,
               doc: "Brand or manufacturer (e.g. Good Smile Company, Bandai), or \"N/A\" if unknown"
      required :description, String,
               doc: "Two or three sentences in Spanish describing the product for a store listing"
      required :error, Anthropic::Boolean,
               doc: "true only if the photo shows no identifiable product (blurry, empty, unrelated)"
      required :error_message, String,
               doc: "Short explanation when error is true; empty string otherwise"
    end

    PROMPT = <<~PROMPT
      This photo shows a product for an online store in Mexico that sells
      Japanese imports: figures, plush, anime and manga merchandise, and similar
      collectibles.

      Identify the product and fill in the schema. Use names exactly as printed
      on the packaging or product where visible, including the character and
      series. Write the description in Spanish for shoppers: what it is, the
      character or series, and notable details such as size, edition or
      condition when they are visible. Do not invent details you cannot see.
    PROMPT

    class << self
      # Tests swap in a fake client here.
      attr_writer :client

      def client
        # Reads ANTHROPIC_API_KEY. The SDK retries rate limits and server errors
        # twice on its own; ItemMetadataJob retries again with longer waits.
        @client ||= Anthropic::Client.new(timeout: 60)
      end
    end

    def initialize(client: self.class.client)
      @client = client
    end

    # @param image_url [String] public URL of the photo (Cloudinary delivery URL)
    # @return [Metadata]
    def call(image_url)
      message = @client.messages.create(
        model: MODEL,
        max_tokens: MAX_TOKENS,
        # A single-photo extraction is simple; low effort keeps thinking short.
        output_config: { effort: :low, format: Metadata },
        messages: [
          {
            role: "user",
            content: [
              { type: "image", source: { type: "url", url: image_url } },
              { type: "text", text: PROMPT }
            ]
          }
        ]
      )

      case message.stop_reason
      when :refusal
        category = message.stop_details&.category
        raise Error, "Claude declined to analyze this photo#{" (#{category})" if category}"
      when :max_tokens
        raise Error, "Claude's reply was cut off before it finished"
      end

      metadata = message.parsed_output
      raise Error, "Claude returned an unexpected response format" unless metadata.is_a?(Metadata)

      metadata
    end
  end
end
