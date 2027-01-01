module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_user

    def self.disconnect_user(user)
      ActionCable.server.remote_connections.where(current_user: user).disconnect
    end

    def connect
      self.current_user = authenticated_user
      self.current_user ||= public_owner if !phone_window && public_single_access?
      reject_unauthorized_connection unless current_user
    end

    def handle_channel_command(payload)
      if phone_window
        return close(reconnect: false) unless authenticated_user == current_user &&
          PhoneAccess::Subscription.allowed?(payload, owner: current_user)
      end

      super
    end

    # An already subscribed socket can receive an update without sending a command.
    def transmit(message)
      return close(reconnect: false) if phone_window && message.key?(:identifier) && authenticated_user != current_user

      super
    end

    private

      def phone_window
        request.get_header(PhoneAccess::Gate::WINDOW)
      end

      def authenticated_user
        user = Session.resume(cookies, window: phone_window)&.user
        return unless user
        return unless user.password_configured?
        return user if Caramelo::AccountMode.multi? || user == User.owner_or_initialize

        nil
      end

      def public_single_access?
        Caramelo::AccountMode.single? &&
          Caramelo::AuthenticationMode.public?
      end

      def public_owner
        User.find_by(email_address: Rails.application.config.x.caramelo.owner_email)
      end
  end
end
