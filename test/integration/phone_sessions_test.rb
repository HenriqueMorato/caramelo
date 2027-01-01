require "test_helper"

class PhoneSessionsTest < ActiveSupport::TestCase
  setup do
    @window = PhoneAccess::Window.new
    @browser = phone_browser(@window)
    @session = User.owner.sessions.create!(phone: true)
  end

  test "phone visits require a current authorized session even on a public desktop" do
    settings = Rails.application.config.x.caramelo
    previous = settings.authentication_mode
    settings.authentication_mode = "public"
    @browser.get "/transactions", headers: { "Turbo-Frame" => "transaction-history" }
    assert_equal 403, @browser.response.status
    assert_not_includes @browser.response.body, "Long-term allocation"

    desktop = ActionDispatch::Integration::Session.new(Rails.application)
    desktop.get "/transactions"
    assert_equal 200, desktop.response.status
  ensure
    settings.authentication_mode = previous
  end

  test "desktop and phone cookies cannot substitute for each other" do
    local = User.owner.sessions.create!
    jar = ActionDispatch::TestRequest.create.cookie_jar
    jar.signed[:session_id] = local.id
    @browser.cookies[:session_id] = jar[:session_id]
    @browser.get "/transactions"
    assert_equal 403, @browser.response.status

    authorize
    desktop = ActionDispatch::Integration::Session.new(Rails.application)
    desktop.cookies[Session::PHONE_COOKIE] = @browser.cookies[Session::PHONE_COOKIE]
    jar.signed[:session_id] = @session.id
    desktop.cookies[:session_id] = jar[:session_id]
    desktop.get "/transactions"
    assert_equal 302, desktop.response.status
    assert_equal "/session/new", URI(desktop.response.location).path
  end

  test "paired visits can read the portfolio and toggle visibility with Turbo" do
    authorize
    [ "/", "/performance", "/performance/methodology", "/positions", "/transactions" ].each do |path|
      @browser.get path
      assert_equal 200, @browser.response.status, path
    end
    assert_includes @browser.response.body, "Long-term allocation"
    assert_not_includes @browser.response.body, "Other owner trade"

    @browser.patch "/money_visibility", params: { hidden: "true" }, as: :turbo_stream
    assert_equal 200, @browser.response.status
    assert_includes @browser.response.body, 'action="refresh"'
    @browser.post "/money_visibility", params: { _method: "patch", hidden: "false" }
    assert_equal 303, @browser.response.status
  end

  test "reading the phone dashboard skips goal evaluation and daily backup scheduling" do
    authorize
    User.owner.investment_goals.create!(target_amount: "24")
    evaluator = InvestmentGoals::Evaluator.method(:call)
    scheduler = Backup::Scheduler.method(:enqueue_if_due)
    InvestmentGoals::Evaluator.define_singleton_method(:call) { |**| raise "Unexpected goal evaluation" }
    Backup::Scheduler.define_singleton_method(:enqueue_if_due) { raise "Unexpected backup" }
    @browser.get "/"
    assert_equal 200, @browser.response.status
  ensure
    InvestmentGoals::Evaluator.define_singleton_method(:call, evaluator)
    Backup::Scheduler.define_singleton_method(:enqueue_if_due, scheduler)
  end

  test "a password reset clears only the phone cookie on the phone" do
    authorize
    @session.user.update!(password_configured_at: nil)
    @browser.get "/transactions"
    assert_equal 403, @browser.response.status
    expired = Array(@browser.response.headers.fetch("Set-Cookie")).join
    assert_includes expired, Session::PHONE_COOKIE
    assert_not_includes expired, "session_id="
  end

  test "revocation, logout and a new activation reject an old cookie" do
    authorize
    fresh = phone_browser(PhoneAccess::Window.new)
    fresh.cookies[Session::PHONE_COOKIE] = @browser.cookies[Session::PHONE_COOKIE]
    fresh.get "/transactions"
    assert_equal 403, fresh.response.status

    @window.revoke(@session.id)
    @browser.get "/transactions"
    assert_equal 403, @browser.response.status
    authorize
    @session.destroy!
    @browser.get "/positions"
    assert_equal 403, @browser.response.status
  end

  test "privileged URLs and alternate formats stay unavailable after sign-in" do
    authorize
    %w[/session/new /passwords/new /settings /trade_export /trade_export.csv /up /market-data/health
       /transactions.json /instruments /trades/new /rails/active_storage/direct_uploads].each do |path|
      @browser.get path
      assert_equal 403, @browser.response.status, path
    end
    %w[/backups/creation /backups/verifications /session /trades /current_market_price_refresh].each do |path|
      @browser.post path
      assert_equal 403, @browser.response.status, path
    end
    @browser.get "/transactions", as: :json
    assert_equal 403, @browser.response.status
    @browser.head "/transactions"
    assert_equal 403, @browser.response.status
    @browser.patch "/money_visibility", params: { hidden: "true" }, as: :json
    assert_equal 403, @browser.response.status
    @browser.post "/money_visibility", params: { _method: "put", hidden: "true" }
    assert_equal 403, @browser.response.status
    @browser.delete "/session"
    assert_equal 403, @browser.response.status
  end

  test "only WebSocket upgrades reach the Cable authentication check" do
    app = ->(env) { [ env.fetch(PhoneAccess::Gate::WINDOW) == @window ? 101 : 403, {}, [] ] }
    request = Rack::MockRequest.new(PhoneAccess::Gate.new(app, window: @window))
    assert_equal 403, request.get("/cable").status
    assert_equal 101, request.get("/cable", "HTTP_UPGRADE" => "websocket").status
  end

  test "only designated assets can pass the gate without authentication" do
    app = ->(_env) { [ 200, {}, [] ] }
    gate = PhoneAccess::Gate.new(app, window: @window, assets: [ "/assets/phone-123abc.css" ])
    request = Rack::MockRequest.new(gate)
    assert_equal 200, request.get("/assets/phone-123abc.css").status
    assert_equal 403, request.get("/assets/other.js").status
    @window.stop
    assert_equal 403, request.get("/assets/phone-123abc.css").status
  end

  private

  def phone_browser(window)
    ActionDispatch::Integration::Session.new(PhoneAccess::Gate.new(Rails.application, window:)).tap(&:https!)
  end

  def authorize
    jar = ActionDispatch::TestRequest.create.cookie_jar
    assert @session.authorize_phone(jar, window: @window)
    @browser.cookies[Session::PHONE_COOKIE] = jar[Session::PHONE_COOKIE]
  end
end
