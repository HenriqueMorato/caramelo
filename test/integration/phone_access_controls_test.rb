require "test_helper"

class PhoneAccessControlsTest < ActionDispatch::IntegrationTest
  setup do
    @config = Rails.application.config.x.caramelo
    @previous = @config.slice(:phone_sharing, :authentication_mode, :account_mode)
    @directory = Dir.mktmpdir
    @origin = Data.define(:url).new("https://phone.example.test")
    @config.phone_sharing = PhoneAccess::Sharing.new(directory: @directory, origin: @origin)
    @host = PhoneAccess::Sharing.new(directory: @directory, origin: @origin)
    self.remote_addr = "127.0.0.1"
  end

  teardown do
    @config.phone_sharing = @previous[:phone_sharing]
    @config.authentication_mode = @previous[:authentication_mode]
    @config.account_mode = @previous[:account_mode]
    FileUtils.remove_entry(@directory)
  end

  test "the desktop can request and stop a visit but cannot report a live URL" do
    get phone_access_path
    assert_response :success
    assert_equal "off", response.parsed_body["state"]
    assert_includes response.headers["Cache-Control"], "no-store"

    post phone_access_path, params: { state: "active", url: "https://other.example.test", activation_id: "old" }
    assert_response :accepted
    id = response.parsed_body.fetch("activation_id")
    assert_not_equal "old", id
    get phone_access_path
    assert_equal({ "state" => "requested", "activation_id" => id, "url" => nil }, response.parsed_body)
    post phone_access_path
    assert_response :conflict

    assert @host.claim(id)
    assert @host.announce(id, state: "active")
    get phone_access_path
    assert_equal({ "state" => "active", "activation_id" => id, "url" => @origin.url }, response.parsed_body)

    delete phone_access_path, params: { activation_id: "old" }
    assert_response :conflict
    assert @host.active?(id)
    delete phone_access_path, params: { activation_id: id }
    assert_response :accepted
    refute @host.active?(id)
    assert_equal "stopping", @host.status.state
  end

  test "no controls without a configured handoff" do
    @config.phone_sharing = nil
    get phone_access_path
    assert_response :not_found
    post phone_access_path
    assert_response :not_found
  end

  test "a remote peer cannot use the controls even with the desktop cookie" do
    self.remote_addr = "192.0.2.1"
    get phone_access_path
    assert_response :not_found
    post phone_access_path, headers: { "X-Forwarded-For" => "127.0.0.1" }
    assert_response :not_found
    assert_equal "off", @host.status.state
  end

  test "a phone visit cannot reach any control route" do
    browser = ActionDispatch::Integration::Session.new(PhoneAccess::Gate.new(Rails.application, window: PhoneAccess::Window.new))
    browser.remote_addr = "127.0.0.1"
    browser.cookies[:session_id] = cookies[:session_id]
    %i[get post delete].each do |verb|
      browser.public_send(verb, phone_access_path)
      assert_equal 403, browser.response.status
    end
    assert_equal "off", @host.status.state
  end

  test "anonymous, public and multi-account visits cannot grant access" do
    sign_out
    post phone_access_path
    assert_redirected_to new_session_path
    @config.authentication_mode = "public"
    post phone_access_path
    assert_response :not_found
    @config.authentication_mode = "password"
    @config.account_mode = "multi"
    sign_in_as(users(:one))
    post phone_access_path
    assert_response :not_found
    assert_equal "off", @host.status.state
  end
end
