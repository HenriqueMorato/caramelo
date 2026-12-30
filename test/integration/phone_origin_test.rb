require "test_helper"

class PhoneOriginTest < ActiveSupport::TestCase
  test "a matching origin does not replace Rails CSRF verification" do
    previous = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true

    # Exercise Rails before the phone route restrictions are applied.
    origin = PhoneAccess::Origin.new("phone.tail123.ts.net")
    endpoint = PhoneAccess::Endpoint.new(Rails.application, origin:)
    browser = ActionDispatch::Integration::Session.new(endpoint)
    browser.host! origin.host
    browser.remote_addr = "127.0.0.1"
    headers = { "X-Forwarded-Proto" => "https", "Origin" => origin.url }

    browser.get "/session/new", headers: headers.merge("X-Forwarded-Host" => "other.test")
    assert_equal 200, browser.response.status
    form = Nokogiri::HTML(browser.response.body).at_css("form[action$='/session']")
    assert_equal "#{origin.url}/session", form["action"]
    token = form.at_css("input[name=authenticity_token]")["value"]

    params = { email_address: "unknown@example.com", password: "invalid" }
    browser.post "/session", params:, headers: headers
    assert_equal 422, browser.response.status
    browser.post "/session", params:, headers: headers.merge("X-CSRF-Token" => token, "Origin" => "https://other.test")
    assert_equal 403, browser.response.status
    browser.post "/session", params:, headers: headers.merge("X-CSRF-Token" => token)
    assert_equal 302, browser.response.status
    assert_equal "#{origin.url}/session/new", browser.response.location
  ensure
    ActionController::Base.allow_forgery_protection = previous
  end
end
