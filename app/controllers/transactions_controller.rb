class TransactionsController < ApplicationController
  def index
    @activity = params[:activity].presence_in(ActivityHistory::FILTERS)
    history = ActivityHistory.new(trades:, income:, activity: params[:activity])
    @has_transactions = history.any?
    @pagy, references = pagy(:offset, history.reference_scope, limit: 50, raise_range_error: true)
    @transactions = history.transactions(references:)
    @reviewable_import_count = owner.corporate_action_imports.reviewable.count
  rescue Pagy::RangeError => error
    redirect_to url_for(page: error.pagy.last), status: :see_other
  end

  private

  def owner
    @owner ||= current_account
  end

  def trades
    @trades ||= begin
      scope = owner.trades
      scope = scope.includes(:instrument, :institution).strict_loading unless %w[income actions].include?(@activity)
      scope
    end
  end

  def income
    @income ||= begin
      scope = owner.corporate_actions
      scope = scope.includes(:instrument, :institution).strict_loading unless @activity == "trades"
      scope
    end
  end
end
