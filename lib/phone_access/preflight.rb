module PhoneAccess
  module Preflight
    def self.failure(
      environment: ActiveRecord::Base.connection_db_config.env_name,
      bind_address: ENV["CARAMELO_BIND_ADDRESS"]
    )
      return "Phone access requires production." unless environment == "production"
      return "Keep the desktop bound to 127.0.0.1." unless bind_address == "127.0.0.1"
      return "Phone access requires single-owner mode." unless Caramelo::AccountMode.single?
      return "Enable password authentication on the desktop." unless Caramelo::AuthenticationMode.password?

      "Set the owner password on the computer." unless User.owner_or_initialize.password_configured?
    end
  end
end
