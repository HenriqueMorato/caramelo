module Authentication
  extend ActiveSupport::Concern

  SESSION_CREATION_RETRIES = 2

  included do
    before_action :require_authentication
    helper_method :authenticated?, :current_user, :current_account, :public_access?, :password_setup_required?, :phone_visit?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private
    def authenticated?
      resume_session
    end

    def current_user
      resume_session&.user
    end

    def current_account
      if Caramelo::AccountMode.single?
        owner = User.owner_or_initialize
        return owner unless owner.persisted?

        return owner
      end

      current_user
    end

    def public_access?
      !phone_visit? && Caramelo::AccountMode.single? && Caramelo::AuthenticationMode.public?
    end

    def phone_visit?
      request.get_header(PhoneAccess::Gate::WINDOW).present?
    end

    def require_authentication
      if phone_visit?
        head :forbidden unless resume_session && phone_request_allowed?
        return
      end

      return unless authentication_required?
      return request_password_setup if password_setup_required?

      resume_session || request_authentication
    end

    def phone_request_allowed?
      case request.request_method
      when "GET"
        request.format.html?
      when "PATCH"
        request.format.html? || request.format.turbo_stream?
      else
        false
      end
    end

    def password_setup_required?
      return false unless authentication_required?

      !User.owner_or_initialize.password_configured?
    end

    def authentication_required?
      Caramelo::AccountMode.multi? ||
        Caramelo::AuthenticationMode.password?
    end

    def resume_session
      session = Current.session ||= find_session_by_cookie
      return unless session
      return session if session.user.password_configured? &&
        (Caramelo::AccountMode.multi? || session.user == User.owner_or_initialize)

      Current.session = nil
      if phone_visit?
        cookies.delete(Session::PHONE_COOKIE, path: "/", secure: true)
      else
        cookies.delete(:session_id)
      end
      nil
    end

    def find_session_by_cookie
      Session.resume(cookies, window: request.get_header(PhoneAccess::Gate::WINDOW))
    end

    def request_authentication
      session[:return_to_after_authenticating] = request.url
      redirect_to new_session_path
    end

    def request_password_setup
      session[:return_to_after_authenticating] = request.url
      redirect_to new_session_path
    end

    def after_authentication_url
      session.delete(:return_to_after_authenticating) || root_url
    end

    def start_new_session_for(user)
      session = create_session_with_retry(user)
      session.tap do |session|
        Current.session = session
        cookies.signed.permanent[:session_id] = { value: session.id, httponly: true, same_site: :lax }
      end
    end

    def create_session_with_retry(user)
      attempts = 0
      begin
        attempts += 1
        user.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip)
      rescue ActiveRecord::StatementTimeout => error
        raise unless error.message.include?("database is locked") && attempts <= SESSION_CREATION_RETRIES

        sleep(attempts * 0.1)
        retry
      end
    end

    def terminate_session
      session = Current.session || resume_session
      session&.destroy
      disconnect_cable_session(session) if session
      Current.session = nil
      cookies.delete(:session_id)
    end

    def disconnect_cable_session(session)
      ApplicationCable::Connection.disconnect_user(session.user)
    rescue StandardError => error
      Rails.logger.warn("Could not disconnect Action Cable session: #{error.class}: #{error.message}")
    end
end
