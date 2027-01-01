require "test_helper"

class PhoneAccess::PreflightTest < ActiveSupport::TestCase
  setup do
    @config = Rails.application.config.x.caramelo
    @account_mode = @config.account_mode
    @authentication_mode = @config.authentication_mode
    @owner_email = @config.owner_email
  end

  teardown do
    @config.account_mode = @account_mode
    @config.authentication_mode = @authentication_mode
    @config.owner_email = @owner_email
  end

  test "rejects the test database even with a configured owner" do
    assert_match(/production/, PhoneAccess::Preflight.failure(bind_address: "127.0.0.1"))
  end

  test "requires a known loopback binding" do
    [ nil, "", "0.0.0.0", "192.168.1.2" ].each do |address|
      assert_match(/127\.0\.0\.1/, preflight(bind_address: address))
    end
  end

  test "rejects public and multi-account installations" do
    @config.authentication_mode = "public"
    assert_match(/password authentication/, preflight)

    @config.authentication_mode = "password"
    @config.account_mode = "multi"
    assert_match(/single-owner/, preflight)
  end

  test "never creates an owner or substitutes another account" do
    @config.owner_email = "missing@example.com"
    assert_no_difference("User.count") { assert_match(/owner password/, preflight) }
  end

  test "requires the configured owner's password to have been set" do
    User.owner.update!(password_configured_at: nil)
    assert_match(/owner password/, preflight)
  end

  test "accepts a local production installation with a password" do
    assert_nil preflight
  end

  private

  def preflight(bind_address: "127.0.0.1")
    PhoneAccess::Preflight.failure(environment: "production", bind_address:)
  end
end
