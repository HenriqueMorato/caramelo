class Session < ApplicationRecord
  belongs_to :user

  PHONE_COOKIE = "__Host-caramelo-phone"

  def self.resume(cookies, window: nil)
    if window
      id = cookies.signed[PHONE_COOKIE]
      return unless id && window.authorized?(id)

      User.owner.sessions.find_by(id:, phone: true)
    elsif (id = cookies.signed[:session_id])
      find_by(id:, phone: false)
    end
  end

  def authorize_phone(cookies, window:)
    return false unless phone? && persisted? && user == User.owner && user.password_configured?
    return false unless window.authorize(id)

    cookies.signed[PHONE_COOKIE] = {
      value: id, path: "/", secure: true, httponly: true, same_site: :strict
    }
    true
  end
end
