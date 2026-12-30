module PhoneAccess
  class Endpoint
    PROXY_HEADERS = %w[
      HTTP_FORWARDED HTTP_X_FORWARDED_ HTTP_CLIENT_IP HTTP_X_REAL_IP
      HTTP_TAILSCALE_ HTTP_X_TAILSCALE_ HTTP_X_AUTH_REQUEST_ HTTP_REMOTE_USER
    ].freeze

    def initialize(app, origin:)
      @app = app
      @origin = origin
    end

    def call(env)
      return [ 403, {}, [] ] unless trusted_proxy?(env) && same_origin?(env)

      # The dedicated loopback proxy replaces the scheme. Discard its headers
      # before Rack, Rails or Cable can interpret a second authority or identity.
      env.delete_if { |key, _| key.start_with?(*PROXY_HEADERS) }
      env["HTTP_HOST"] = env["SERVER_NAME"] = @origin.host
      env["SERVER_PORT"] = @origin.port.to_s
      env["rack.url_scheme"] = @origin.scheme
      env["HTTPS"] = "on"
      @app.call(env)
    end

    private

      def trusted_proxy?(env)
        env["REMOTE_ADDR"] == "127.0.0.1" &&
          env["HTTP_X_FORWARDED_PROTO"] == @origin.scheme &&
          [ @origin.host, "#{@origin.host}:#{@origin.port}" ].include?(env["HTTP_HOST"])
      end

      def same_origin?(env)
        return env["HTTP_ORIGIN"] == @origin.url if env.key?("HTTP_ORIGIN")

        %w[GET HEAD].include?(env["REQUEST_METHOD"]) && !env.key?("HTTP_UPGRADE") && env["PATH_INFO"] != "/cable"
      end
  end
end
