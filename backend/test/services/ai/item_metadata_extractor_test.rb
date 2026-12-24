# frozen_string_literal: true

require "test_helper"

class Ai::ItemMetadataExtractorTest < ActiveSupport::TestCase
  test "sends one standalone Haiku 5.5 request per photo with the schema and image URL" do
    client = FakeAnthropicClient.new(FakeAnthropicClient.metadata, FakeAnthropicClient.metadata(name: "Plush"))
    extractor = Ai::ItemMetadataExtractor.new(client:)

    first = extractor.call("https://cdn.example.com/a.jpg")
    extractor.call("https://cdn.example.com/b.jpg")

    assert_equal "Nendoroid Miku", first.name
    assert_equal 2, client.requests.size
    client.requests.each_with_index do |request, i|
      assert_equal "claude-haiku-5-5", request[:model]
      assert_equal({ effort: :low, format: Ai::ItemMetadataExtractor::Metadata }, request[:output_config])
      # Each request carries only its own photo: no shared conversation history.
      assert_equal 1, request[:messages].size
      image = request[:messages].first[:content].first
      assert_equal %w[a b][i], image.dig(:source, :url)[/(\w)\.jpg/, 1]
      assert_nil request[:temperature]
    end
  end

  test "raises Error on a refusal" do
    refusal = FakeAnthropicClient::Message.new(
      stop_reason: :refusal, stop_details: Struct.new(:category).new(:general_harms), parsed_output: nil
    )
    error = assert_raises(Ai::ItemMetadataExtractor::Error) do
      Ai::ItemMetadataExtractor.new(client: FakeAnthropicClient.new(refusal)).call("https://x/y.jpg")
    end
    assert_match "declined", error.message
    assert_match "general_harms", error.message
  end

  test "raises Error when the reply is cut off or malformed" do
    cut_off = FakeAnthropicClient::Message.new(stop_reason: :max_tokens, parsed_output: nil)
    malformed = FakeAnthropicClient::Message.new(stop_reason: :end_turn, parsed_output: nil)

    [ cut_off, malformed ].each do |reply|
      assert_raises(Ai::ItemMetadataExtractor::Error) do
        Ai::ItemMetadataExtractor.new(client: FakeAnthropicClient.new(reply)).call("https://x/y.jpg")
      end
    end
  end
end
