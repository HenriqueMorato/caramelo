module PhoneAccess
  # The phone listener wraps this gate with the HTTPS origin check.
  class Gate
    WINDOW = "caramelo.phone_window"
    VIEWS = %w[/ /positions /transactions /performance /performance/methodology].freeze

    def initialize(app, window:, assets: [])
      @app = app
      @window = window
      @assets = assets.to_set.freeze
    end

    def call(env)
      return [ 403, {}, [] ] unless @window.active? && allowed?(env)

      env[WINDOW] = @window
      @app.call(env)
    end

    private

      def allowed?(env)
        path = env["PATH_INFO"]
        case env["REQUEST_METHOD"]
        when "GET"
          VIEWS.include?(path) ||
            (path == "/cable" && env["HTTP_UPGRADE"].to_s.casecmp?("websocket")) ||
            (path.start_with?("/assets/") && @assets.include?(path))
        when "PATCH", "POST"
          # Rails resolves the form's POST method override before authentication.
          path == "/money_visibility"
        else
          false
        end
      end
  end
end
