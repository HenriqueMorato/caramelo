module PhoneAccess
  module Subscription
    def self.allowed?(command, owner:)
      return false unless command.is_a?(Hash) && command["identifier"].is_a?(String)
      return true if command["command"] == "unsubscribe"
      return false unless command["command"] == "subscribe"

      channel = ActiveSupport::JSON.decode(command["identifier"])
      return false unless channel.is_a?(Hash) && channel["channel"] == "Turbo::StreamsChannel"
      return false unless channel["signed_stream_name"].is_a?(String)

      stream = Turbo::StreamsChannel.verified_stream_name(channel["signed_stream_name"])
      name, identifier = stream.to_s.split(":", 2)
      return false unless name == MarketPrice::Broadcaster::STREAM_NAME

      instrument = GlobalID.parse(identifier)
      return false unless instrument && instrument.app == GlobalID.app && instrument.model_name == "Instrument"

      owner.trades.exists?(instrument_id: instrument.model_id) ||
        owner.corporate_actions.effective.where(effective_on: ..Date.current).exists?(instrument_id: instrument.model_id)
    rescue JSON::ParserError
      false
    end
  end
end
