require "uri"

module PhoneAccess
  class Origin
    LABEL = /[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?/
    NODE_NAME = /\A#{LABEL}\.#{LABEL}\.ts\.net\z/

    delegate :host, :port, :scheme, to: :@uri
    alias_method :rp_id, :host

    # Accept the dedicated node's DNS name from the host, never a request header.
    def initialize(verified_hostname)
      name = verified_hostname.to_s.delete_suffix(".").downcase(:ascii)
      raise ArgumentError, "Expected a Tailscale node name" unless NODE_NAME.match?(name)

      @uri = URI::HTTPS.build(host: name.freeze)
    end

    def url
      @uri.origin
    end

    def url_options
      { host:, protocol: scheme }
    end
  end
end
