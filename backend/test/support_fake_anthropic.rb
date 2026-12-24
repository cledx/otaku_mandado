# frozen_string_literal: true

# Stand-in for Anthropic::Client in tests: records each messages.create call
# and answers from a queue of canned replies (a message double or an error).
class FakeAnthropicClient
  Message = Struct.new(:stop_reason, :stop_details, :parsed_output, keyword_init: true)

  attr_reader :requests

  def initialize(*replies)
    @replies = replies
    @requests = []
  end

  def messages = self

  def create(**params)
    @requests << params
    reply = @replies.shift || raise("FakeAnthropicClient: no reply queued")
    raise reply if reply.is_a?(Exception)

    reply
  end

  def self.metadata(name: "Nendoroid Miku", brand: "Good Smile Company",
                    description: "Figura coleccionable de Hatsune Miku.", error: false, error_message: "")
    Message.new(
      stop_reason: :end_turn,
      parsed_output: Ai::ItemMetadataExtractor::Metadata.new(name:, brand:, description:, error:, error_message:)
    )
  end

  def self.status_error(klass, status)
    klass.new(url: URI("https://api.anthropic.com/v1/messages"), status:, headers: {}, body: nil,
              request: nil, response: nil, message: "simulated #{status}")
  end
end
