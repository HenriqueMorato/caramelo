class MoneyVisibilitiesController < ApplicationController
  def update
    hidden = params.expect(:hidden)
    raise ActionController::BadRequest, "hidden must be true or false" unless %w[true false].include?(hidden)

    session[:money_values_hidden] = hidden == "true"

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.refresh(request_id: nil, method: :morph, scroll: :preserve)
      end
      format.html { redirect_back fallback_location: root_path, status: :see_other }
    end
  end
end
