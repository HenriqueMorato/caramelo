require "test_helper"

class PhoneAccess::SharingTest < ActiveSupport::TestCase
  VerifiedOrigin = Data.define(:url)

  setup do
    @directory = Dir.mktmpdir
    @now = 100
    @desktop = sharing
    @host = sharing
    @session = User.owner.sessions.create!
  end

  teardown do
    FileUtils.remove_entry(@directory)
  end

  test "only a fresh host confirmation advertises the verified URL" do
    assert_status "off"
    id = request
    assert_status "requested", id
    refute @host.announce(id, state: "active")
    refute @desktop.active?(id)
    assert @host.claim(id)
    assert_status "starting", id
    refute @host.announce(id, state: "unexpected")
    @now += 4
    assert @host.announce(id, state: "starting")
    @now += 4
    assert @host.announce(id, state: "active")
    assert_status "active", id, "https://phone.example.test"
    assert @host.active?(id)
    refute @desktop.active?("another")
    refute @host.announce(id, state: "starting")
    assert @host.announce(id, state: "active")
  end

  test "simultaneous desktop requests issue a single activation" do
    ids = race { |client| client.request(session: @session) }.compact
    assert_equal 1, ids.size
    assert_status "requested", ids.first
  end

  test "a grant can be claimed once by one host" do
    id = request
    hosts = [ sharing, sharing ]
    assert_equal 1, race(hosts) { |host| host.claim(id) }.count(true)
    assert_equal 1, hosts.count { |host| host.announce(id, state: "active") }
    assert_nil request
    assert_status "active", id, "https://phone.example.test"
  end

  test "replacing an unclaimed request rejects old starts and late stops" do
    first = request
    assert @desktop.stop(first, session: @session)
    assert_status "off"
    second = request
    assert_not_equal first, second
    refute @host.claim(first)
    refute @desktop.stop(first, session: @session)
    refute @host.confirm_removed(first)
    assert @host.claim(second)
    assert_status "starting", second
  end

  test "a stop while starting denies a delayed activation" do
    id = request
    assert @host.claim(id)
    assert @desktop.stop(id, session: @session)
    assert_status "stopping", id
    refute @host.announce(id, state: "active")
    assert @host.confirm_removed(id)
    refute @host.active?(id)
  end

  test "an interrupted stop never reopens the visit and needs verified removal" do
    id = start_visit
    assert @desktop.stop(id, session: @session)
    refute @desktop.active?(id)
    @now += 4
    assert @desktop.stop(id, session: @session)
    @now += 1
    assert_status "stale", id
    assert_nil request
    refute @host.announce(id, state: "active")
    assert sharing.confirm_removed(id)
    assert_status "off"
    assert_not_equal id, request
  end

  test "the request deadline is independent of the active heartbeat" do
    id = request
    @now += 29
    assert_status "requested", id
    @now += 1
    refute @host.claim(id)
    assert_status "stale", id
  end

  test "a restarted host cannot replay the existing claim or renew expired state" do
    id = start_visit
    restarted = sharing
    refute restarted.active?(id)
    refute restarted.claim(id)
    refute restarted.announce(id, state: "active")
    @now += 5
    refute @host.active?(id)
    assert_status "stale", id
    @now -= 3
    refute @host.announce(id, state: "active")
    assert_status "stale", id
  end

  test "a backwards clock invalidates permission" do
    id = start_visit
    @now -= 1
    assert_status "stale", id
    refute @host.active?(id)
  end

  test "a hostname change cannot carry over the old permission" do
    id = start_visit
    refute sharing("https://new.example.test").active?(id)
    assert_status "stale", id
  end

  test "a failed host cannot silently return to active or disclose a URL" do
    id = start_visit
    assert @host.announce(id, state: "failed")
    assert_status "failed", id
    refute @host.announce(id, state: "active")
    refute @host.active?(id)
  end

  test "resetting the owner password invalidates the visit and the original desktop session" do
    id = start_visit
    Caramelo::PasswordProvisioner.reset(user: User.owner, password: "Recoveredpass1!", password_confirmation: "Recoveredpass1!")
    refute @host.announce(id, state: "active")
    assert_status "stale", id
    assert @host.confirm_removed(id)
    assert_nil request
  end

  test "only a live local owner session can issue or withdraw a grant" do
    unauthorized = [ nil, users(:one).sessions.create!, User.owner.sessions.create!(phone: true), User.owner.sessions.new ]
    unauthorized.each { |session| assert_nil @desktop.request(session:) }
    id = start_visit
    unauthorized.each { |session| refute @desktop.stop(id, session:) }
    assert @host.active?(id)
    User.owner.update!(password_configured_at: nil)
    refute @host.active?(id)
  end

  test "switching away from single-owner password authentication ends access" do
    config = Rails.application.config.x.caramelo
    previous = config.authentication_mode
    id = start_visit
    config.authentication_mode = "public"
    refute @host.active?(id)
    assert_status "stale", id
  ensure
    config.authentication_mode = previous
  end

  private

    def race(clients = [ sharing, sharing ])
      ready = Queue.new
      start = Queue.new
      attempts = clients.map do |client|
        Thread.new do
          ready << true
          start.pop
          yield client
        end
      end
      clients.size.times { ready.pop }
      clients.size.times { start << true }
      attempts.map(&:value)
    end

    def sharing(url = "https://phone.example.test")
      PhoneAccess::Sharing.new(directory: @directory, origin: VerifiedOrigin.new(URI(url).origin), clock: -> { @now })
    end

    def request
      @desktop.request(session: @session)
    end

    def start_visit
      id = request
      assert @host.claim(id)
      assert @host.announce(id, state: "active")
      id
    end

    def assert_status(state, id = nil, url = nil)
      assert_equal({ state:, activation_id: id, url: }, @desktop.status.to_h)
    end
end
