require "test_helper"

class PhoneAccess::SubscriptionTest < ActiveSupport::TestCase
  test "allows a signed price stream for an instrument in the owner's portfolio" do
    command = subscribe(MarketPrice::Broadcaster::STREAM_NAME, instruments(:voo_arcx))
    assert allowed?(command)
    assert allowed?(command.merge("command" => "unsubscribe"))
    refute allowed?(subscribe(MarketPrice::Broadcaster::STREAM_NAME, instruments(:petr4_bvmf)))
  end

  test "rejects valid signatures for other streams and other model types" do
    refute allowed?(subscribe(RefreshStatus::Broadcaster::STREAM_NAME))
    refute allowed?(subscribe(MarketPrice::Broadcaster::STREAM_NAME, User.owner))
    refute allowed?(subscribe(MarketPrice::Broadcaster::STREAM_NAME, "invalid"))
    refute allowed?(subscribe("market_data_health"))
  end

  test "malformed subscriptions, unsupported channels and arbitrary commands fail closed" do
    refute allowed?(nil)
    refute allowed?({ "command" => "message", "identifier" => "{}" })
    refute allowed?({ "command" => "subscribe" })
    refute allowed?({ "command" => "subscribe", "identifier" => { channel: "Turbo::StreamsChannel" }.to_json })
    [ "malformed", "[]", "{}", nil, { channel: "Turbo::StreamsChannel", signed_stream_name: "bad" }.to_json ].each do |id|
      refute allowed?({ "command" => "subscribe", "identifier" => id })
    end
  end

  private

  def allowed?(command)
    PhoneAccess::Subscription.allowed?(command, owner: User.owner)
  end

  def subscribe(*streamables)
    token = Turbo::StreamsChannel.signed_stream_name(streamables)
    { "command" => "subscribe", "identifier" => { channel: "Turbo::StreamsChannel", signed_stream_name: token }.to_json }
  end
end
