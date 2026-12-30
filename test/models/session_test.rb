require "test_helper"

class SessionTest < ActiveSupport::TestCase
  setup do
    @cookies = ActionDispatch::TestRequest.create("HTTPS" => "on").cookie_jar
    @window = PhoneAccess::Window.new
    @session = User.owner.sessions.create!(phone: true)
  end

  test "a phone cookie is host-only, HTTPS-only and scoped to its visit" do
    assert @session.authorize_phone(@cookies, window: @window)
    assert_equal @session, Session.resume(@cookies, window: @window)
    assert_nil Session.resume(@cookies)
    response = ActionDispatch::TestResponse.new
    @cookies.write(response)
    cookie = response.headers.fetch("Set-Cookie")
    assert_match(/\A__Host-caramelo-phone=/, cookie)
    assert_match(/path=\//i, cookie)
    assert_match(/secure/i, cookie)
    assert_match(/httponly/i, cookie)
    assert_match(/samesite=strict/i, cookie)
    assert_no_match(/domain=/i, cookie)
  end

  test "the wrong session type, owner, unset password and closed visit cannot receive a phone cookie" do
    refute User.owner.sessions.create!.authorize_phone(@cookies, window: @window)
    refute User.owner.sessions.new(phone: true).authorize_phone(@cookies, window: @window)
    refute users(:one).sessions.create!(phone: true).authorize_phone(@cookies, window: @window)
    @session.user.update!(password_configured_at: nil)
    refute @session.authorize_phone(@cookies, window: @window)
    @session.user.update!(password_configured_at: Time.current)
    @window.stop
    refute @session.authorize_phone(@cookies, window: @window)
    assert_nil @cookies[Session::PHONE_COOKIE]
  end

  test "a desktop row cannot be resumed through a phone cookie" do
    local = User.owner.sessions.create!
    @window.authorize(local.id)
    @cookies.signed[Session::PHONE_COOKIE] = local.id
    assert_nil Session.resume(@cookies, window: @window)
  end
end
