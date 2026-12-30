class PhoneAccessController < ApplicationController
  before_action :require_desktop_owner
  skip_before_action :schedule_daily_backup

  def show
    render json: @sharing.status.to_h
  end

  def create
    id = @sharing.request(session: Current.session)
    return head :conflict unless id

    render json: { activation_id: id }, status: :accepted
  end

  def destroy
    stopped = @sharing.stop(params.expect(:activation_id), session: Current.session)
    head stopped ? :accepted : :conflict
  end

  private

    def require_desktop_owner
      no_store
      @sharing = Rails.application.config.x.caramelo.phone_sharing
      head :not_found unless @sharing && request.local? && !phone_visit? && Caramelo::AccountMode.single? &&
        Caramelo::AuthenticationMode.password? && authenticated? && current_user == User.owner
    end
end
