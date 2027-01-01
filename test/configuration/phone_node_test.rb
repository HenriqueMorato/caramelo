require "test_helper"

class PhoneNodeTest < ActiveSupport::TestCase
  setup do
    @project = YAML.safe_load_file(Rails.root.join("compose.phone-node.yaml"))
    @node = @project.fetch("services").fetch("node")
  end

  test "the node is isolated from application services and volumes" do
    app = YAML.safe_load_file(Rails.root.join("compose.yaml"), aliases: true)
    assert_not_equal app.fetch("name"), @project.fetch("name")
    assert_equal [ "node" ], @project.fetch("services").keys
    assert_equal({ "identity" => nil }, @project.fetch("volumes"))
    assert_equal [ "identity:/var/lib/tailscale" ], @node.fetch("volumes")
    assert_not app.fetch("services").values.any? { |service| service.fetch("image").include?("tailscale") }
  end

  test "a pinned userspace daemon starts without publishing a service" do
    assert_match %r{\Atailscale/tailscale:v\d+\.\d+\.\d+@sha256:[0-9a-f]{64}\z}, @node.fetch("image")
    assert_equal "${CARAMELO_PHONE_NODE_NAME:-maple}", @node.fetch("hostname")
    assert_equal [ "/usr/local/bin/tailscaled" ], @node.fetch("entrypoint")
    assert_equal %w[--tun=userspace-networking --statedir=/var/lib/tailscale --no-logs-no-support], @node.fetch("command")
    assert_equal "no", @node.fetch("restart")
    assert_equal "none", @node.dig("logging", "driver")
  end

  test "only the private state and runtime paths are writable" do
    assert_equal %w[cap_drop command entrypoint hostname image logging read_only restart security_opt tmpfs volumes], @node.keys.sort
    assert @node.fetch("read_only")
    assert_equal [ "ALL" ], @node.fetch("cap_drop")
    assert_equal [ "no-new-privileges:true" ], @node.fetch("security_opt")
    assert_equal %w[/run/tailscale /tmp], @node.fetch("tmpfs").map { |mount| mount.split(":").first }
  end
end
