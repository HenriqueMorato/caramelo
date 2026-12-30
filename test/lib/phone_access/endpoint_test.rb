require "test_helper"

class PhoneAccess::EndpointTest < ActiveSupport::TestCase
  setup do
    @origin = PhoneAccess::Origin.new("phone.tail123.ts.net")
    @headers = {
      "REMOTE_ADDR" => "127.0.0.1", "HTTP_X_FORWARDED_PROTO" => "https",
      "HTTP_HOST" => @origin.host, "REQUEST_METHOD" => "GET", "PATH_INFO" => "/"
    }
    @endpoint = PhoneAccess::Endpoint.new(->(env) { [ 200, {}, [ env ] ] }, origin: @origin)
  end

  test "only accepts the loopback hop, HTTPS and the configured authority" do
    [
      { "REMOTE_ADDR" => "192.0.2.1" },
      { "HTTP_HOST" => "other.tail123.ts.net" },
      { "HTTP_HOST" => "#{@origin.host}:8443" },
      { "HTTP_HOST" => nil, "HTTP_X_FORWARDED_HOST" => @origin.host },
      { "HTTP_X_FORWARDED_PROTO" => nil, "HTTPS" => "on" },
      { "HTTP_X_FORWARDED_PROTO" => "http" },
      { "HTTP_X_FORWARDED_PROTO" => "http, https" }
    ].each do |headers|
      assert_equal [ 403, {}, [] ], @endpoint.call(@headers.merge(headers))
    end
  end

  test "Rails sees only the configured origin and no client-supplied proxy identity" do
    headers = {
      "HTTP_HOST" => "#{@origin.host}:443", "HTTP_FORWARDED" => "host=outside.test;proto=http",
      "HTTP_X_FORWARDED_HOST" => "outside.test", "HTTP_X_FORWARDED_PORT" => "80",
      "HTTP_X_FORWARDED_FOR" => "192.0.2.1, 127.0.0.1", "HTTP_X_FORWARDED_SSL" => "off",
      "HTTP_CLIENT_IP" => "192.0.2.1", "HTTP_X_REAL_IP" => "192.0.2.1",
      "HTTP_TAILSCALE_USER_LOGIN" => "someone", "HTTP_TAILSCALE_APP_CAPABILITIES" => "admin",
      "HTTP_X_TAILSCALE_USER_NAME" => "someone", "HTTP_X_AUTH_REQUEST_USER" => "someone",
      "HTTP_REMOTE_USER" => "someone", "SERVER_NAME" => "localhost", "SERVER_PORT" => "3000"
    }
    status, _, body = @endpoint.call(@headers.merge(headers))
    assert_equal 200, status
    request = ActionDispatch::Request.new(body.first)
    assert_equal @origin.url, request.base_url
    assert_equal @origin.host, request.server_name
    assert_equal 443, request.server_port
    assert_equal "127.0.0.1", request.ip
    assert_empty body.first.keys.grep(/FORWARDED|TAILSCALE|AUTH_REQUEST|REMOTE_USER|CLIENT_IP|REAL_IP/)
  end

  test "only ordinary GET and HEAD allow an absent origin" do
    %w[GET HEAD].each do |method|
      assert_equal 200, status_for("REQUEST_METHOD" => method)
    end
    %w[POST PUT PATCH DELETE OPTIONS].each do |method|
      assert_equal 403, status_for("REQUEST_METHOD" => method)
      assert_equal 200, status_for("REQUEST_METHOD" => method, "HTTP_ORIGIN" => @origin.url)
    end
    [ "", "null", "http://#{@origin.host}", "#{@origin.url}:8443", "https://outside.test" ].each do |origin|
      assert_equal 403, status_for("HTTP_ORIGIN" => origin)
    end
  end

  test "requires the exact HTTPS origin on Cable and other upgrades" do
    assert_equal 403, status_for("PATH_INFO" => "/cable")
    assert_equal 403, status_for("HTTP_UPGRADE" => "websocket")
    upgrade = { "PATH_INFO" => "/cable", "HTTP_UPGRADE" => "websocket" }
    assert_equal 403, status_for(upgrade.merge("HTTP_ORIGIN" => "https://outside.test"))
    assert_equal 200, status_for(upgrade.merge("HTTP_ORIGIN" => @origin.url))
  end

  private

  def status_for(headers)
    @endpoint.call(@headers.merge(headers)).first
  end
end
