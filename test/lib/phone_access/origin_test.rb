require "test_helper"

class PhoneAccess::OriginTest < ActiveSupport::TestCase
  test "the node DNS name determines both WebAuthn and generated Rails URLs" do
    origin = PhoneAccess::Origin.new("Phone-1.Tail123.ts.net.")

    assert_equal "phone-1.tail123.ts.net", origin.rp_id
    assert_equal "https", origin.scheme
    assert_equal 443, origin.port
    assert_equal "https://phone-1.tail123.ts.net", origin.url
    assert_equal "#{origin.url}/transactions", Rails.application.routes.url_helpers.transactions_url(origin.url_options)
  end

  test "rejects incomplete names, alternate domains and URL components" do
    [
      nil, "", "127.0.0.1", "localhost", "tail.ts.net", "*.tail.ts.net",
      "node.tail.ts.net.example", "node.tail.ts.net:8443", "user@node.tail.ts.net",
      "https://node.tail.ts.net", "node.tail.ts.net/", "node.tail.ts.net\n",
      "-node.tail.ts.net", "node.tail-.ts.net", "K.tail.ts.net", "#{"x" * 64}.tail.ts.net"
    ].each do |hostname|
      assert_raises(ArgumentError) { PhoneAccess::Origin.new(hostname) }
    end
  end
end
