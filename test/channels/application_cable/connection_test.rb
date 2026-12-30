require "test_helper"

class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  test "rejects clients without a session" do
    assert_reject_connection { connect }
  end

  test "connects public single-account clients as the owner" do
    previous = Rails.application.config.x.caramelo.authentication_mode
    Rails.application.config.x.caramelo.authentication_mode = "public"

    connect

    assert_equal User.owner, connection.current_user
  ensure
    Rails.application.config.x.caramelo.authentication_mode = previous
  end

  test "keeps multi-account clients protected when public authentication is configured" do
    previous_mode = Rails.application.config.x.caramelo.account_mode
    previous_authentication = Rails.application.config.x.caramelo.authentication_mode
    Rails.application.config.x.caramelo.account_mode = "multi"
    Rails.application.config.x.caramelo.authentication_mode = "public"

    assert_reject_connection { connect }
  ensure
    Rails.application.config.x.caramelo.account_mode = previous_mode
    Rails.application.config.x.caramelo.authentication_mode = previous_authentication
  end

  test "connects authenticated clients as their session user" do
    user = users(:owner)
    session = user.sessions.create!
    cookies.signed[:session_id] = session.id

    connect

    assert_equal user, connection.current_user
  end

  test "connects another account only in multi-account mode" do
    previous = Rails.application.config.x.caramelo.account_mode
    Rails.application.config.x.caramelo.account_mode = "multi"
    user = users(:one)
    cookies.signed[:session_id] = user.sessions.create!.id

    connect

    assert_equal user, connection.current_user
  ensure
    Rails.application.config.x.caramelo.account_mode = previous
  end

  test "rejects another account after switching back to single-account mode" do
    user = users(:one)
    cookies.signed[:session_id] = user.sessions.create!.id

    assert_reject_connection { connect }
  end

  test "rejects a session whose password has not been configured" do
    previous = Rails.application.config.x.caramelo.account_mode
    Rails.application.config.x.caramelo.account_mode = "multi"
    user = users(:one)
    user.update!(password_configured_at: nil)
    cookies.signed[:session_id] = user.sessions.create!.id

    assert_reject_connection { connect }
  ensure
    Rails.application.config.x.caramelo.account_mode = previous
  end

  test "rejects a session safely when the configured owner is missing" do
    previous = Rails.application.config.x.caramelo.owner_email
    user = users(:one)
    cookies.signed[:session_id] = user.sessions.create!.id
    Rails.application.config.x.caramelo.owner_email = "missing-owner@example.com"

    assert_reject_connection { connect }
  ensure
    Rails.application.config.x.caramelo.owner_email = previous
  end

  test "desktop connections retain their ordinary channel policy" do
    cookies.signed[:session_id] = User.owner.sessions.create!.id
    connect
    command = { "command" => "message", "identifier" => "desktop" }
    assert_equal [ command ], capture_commands { connection.handle_channel_command(command) }
  end

  test "phone connections reject public access and desktop cookies" do
    settings = Rails.application.config.x.caramelo
    previous = settings.authentication_mode
    settings.authentication_mode = "public"
    window = PhoneAccess::Window.new
    assert_reject_connection { connect env: { PhoneAccess::Gate::WINDOW => window } }
    cookies.signed[:session_id] = User.owner.sessions.create!.id
    assert_reject_connection { connect env: { PhoneAccess::Gate::WINDOW => window } }
  ensure
    settings.authentication_mode = previous
  end

  test "phone cookies only work for the authorized activation" do
    connect_phone
    assert_equal User.owner, connection.current_user
    assert_reject_connection { connect }
    assert_reject_connection { connect env: { PhoneAccess::Gate::WINDOW => PhoneAccess::Window.new } }
  end

  test "a phone can subscribe to its prices but cannot replay the subscription after revocation" do
    connect_phone
    token = Turbo::StreamsChannel.signed_stream_name([ MarketPrice::Broadcaster::STREAM_NAME, instruments(:voo_arcx) ])
    identifier = { channel: "Turbo::StreamsChannel", signed_stream_name: token }.to_json
    command = { "command" => "subscribe", "identifier" => identifier }
    commands = capture_commands do
      connection.handle_channel_command(command)
      @window.revoke(@phone.id)
      assert_disconnected { connection.handle_channel_command(command) }
    end
    assert_equal [ command ], commands
  end

  test "a phone cannot use another channel" do
    connect_phone
    assert_disconnected { connection.handle_channel_command("command" => "message") }
  end

  test "outgoing data stops when a subscribed phone loses its session" do
    connect_phone
    messages = []
    socket = Object.new
    socket.define_singleton_method(:transmit) { |message| messages << message }
    connection.define_singleton_method(:websocket) { socket }
    connection.define_singleton_method(:encode) { |message| message }
    connection.transmit(type: "ping")
    connection.transmit(identifier: "prices", message: "before")
    @phone.destroy!
    assert_disconnected { connection.transmit(identifier: "prices", message: "after") }
    assert_equal [ { type: "ping" }, { identifier: "prices", message: "before" } ], messages
  end

  test "disconnects cable connections for a user" do
    calls = []
    user = users(:one)
    remote_connections = Object.new
    remote_connections.define_singleton_method(:where) do |conditions|
      calls << conditions
      self
    end
    remote_connections.define_singleton_method(:disconnect) { calls << :disconnect }

    with_stubbed_method(ActionCable.server, :remote_connections, -> { remote_connections }) do
      ApplicationCable::Connection.disconnect_user(user)
    end

    assert_equal [ { current_user: user }, :disconnect ], calls
  end

  private

  def connect_phone
    @window = PhoneAccess::Window.new
    @phone = User.owner.sessions.create!(phone: true)
    @window.authorize(@phone.id)
    cookies.signed[Session::PHONE_COOKIE] = @phone.id
    connect env: { PhoneAccess::Gate::WINDOW => @window }
  end

  def capture_commands
    commands = []
    subscriptions = Object.new
    subscriptions.define_singleton_method(:execute_command) { |payload| commands << payload }
    with_stubbed_method(connection, :subscriptions, -> { subscriptions }) { yield }
    commands
  end

  def assert_disconnected
    calls = []
    with_stubbed_method(connection, :close, ->(reconnect:) { calls << reconnect }) { yield }
    assert_equal [ false ], calls
  end

  def with_stubbed_method(object, method_name, replacement)
    original = object.method(method_name)
    object.define_singleton_method(method_name, replacement)
    yield
  ensure
    object.define_singleton_method(method_name, original)
  end
end
