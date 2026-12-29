require "test_helper"

class PhoneProfileTest < ActiveSupport::TestCase
  setup do
    @services = YAML.safe_load_file(Rails.root.join("compose.yaml"), aliases: true).fetch("services")
    @phone = @services.fetch("phone")
  end

  test "phone checks are opt-in and use the desktop image without running the web entrypoint" do
    assert_equal [ "phone" ], @phone.fetch("profiles")
    assert_equal @services.fetch("web").fetch("image"), @phone.fetch("image")
    assert_equal [ "./bin/rails", "runner", "script/phone_server.rb" ], @phone.fetch("entrypoint")
    assert_equal "service_healthy", @phone.dig("depends_on", "web", "condition")
    assert_equal "no", @phone.fetch("restart")
  end

  test "phone has no network, privileged access or writable portfolio storage" do
    assert_equal "none", @phone.fetch("network_mode")
    assert_not @phone.key?("ports")
    assert_not @phone["privileged"]
    assert_equal [ "ALL" ], @phone.fetch("cap_drop")
    assert_equal [ "no-new-privileges:true" ], @phone.fetch("security_opt")
    assert_equal [ "storage:/rails/storage:ro" ], @phone.fetch("volumes")
  end

  test "phone checks the same configured bind address used to publish the desktop" do
    binding = @phone.fetch("environment").fetch("CARAMELO_BIND_ADDRESS")
    assert_equal "${CARAMELO_BIND_ADDRESS:-127.0.0.1}", binding
    assert @services.fetch("web").fetch("ports").first.start_with?("#{binding}:")
  end
end
