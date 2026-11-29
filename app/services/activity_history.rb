class ActivityHistory
  FILTERS = %w[trades income actions].freeze
  REFERENCE_COLUMNS = %i[record_type record_id].freeze

  attr_reader :activity

  def initialize(trades:, income:, activity: nil)
    @trades = trades
    @income = income
    @activity = activity.presence_in(FILTERS)
  end

  def any?
    return reference_scope.exists? unless activity

    selected_scope.exists? || unselected_transactions_exist?
  end

  def reference_scope
    @reference_scope ||= if activity
      selected_reference_scope
    else
      feed_relation.select(*REFERENCE_COLUMNS)
    end
  end

  def transactions(references: nil)
    references ||= ordered_references
    records_by_reference(references).values_at(*references.map { |reference| reference_pair(reference) }).compact
  end

  private

  attr_reader :trades, :income

  def ordered_references
    @ordered_references ||= reference_scope.to_a
  end

  def selected_reference_scope
    model, date_column = {
      "trades" => [ Trade, :traded_on ],
      "income" => [ CorporateAction, :paid_on ],
      "actions" => [ CorporateAction, :effective_on ]
    }.fetch(activity)
    table = model.arel_table

    selected_scope.except(:select, :order, :includes, :preload, :eager_load).select(
      Arel::Nodes.build_quoted(model.name).as("record_type"),
      table[:id].as("record_id")
    ).reorder(date_column => :desc, created_at: :desc, id: :desc)
  end

  def feed_relation
    Trade.with(activity_entries: cte_expression)
      .from("activity_entries")
      .order(occurred_on: :desc, created_at: :desc, record_type: :desc, record_id: :desc)
  end

  def cte_expression
    [
      reference_relation(trades, model: Trade, date_column: :traded_on),
      reference_relation(cash_income, model: CorporateAction, date_column: :paid_on),
      reference_relation(quantity_actions, model: CorporateAction, date_column: :effective_on)
    ]
  end

  def reference_relation(scope, model:, date_column:)
    table = model.arel_table
    scope.except(:select, :order, :includes, :preload, :eager_load).select(
      Arel::Nodes.build_quoted(model.name).as("record_type"),
      table[:id].as("record_id"),
      table[date_column].as("occurred_on"),
      table[:created_at]
    )
  end

  def records_by_reference(references)
    {}.tap do |records|
      load_records(records, scope: trades, model: Trade, references:)
      load_records(records, scope: income, model: CorporateAction, references:)
    end
  end

  def load_records(records, scope:, model:, references:)
    ids = references.filter_map do |reference|
      type, id = reference_pair(reference)
      id if type == model.name
    end
    scope.where(id: ids).each { |record| records[[ model.name, record.id ]] = record } if ids.any?
  end

  def reference_pair(reference)
    [ reference.record_type, reference.record_id ]
  end

  def cash_income
    @cash_income ||= income.cash_actions
  end

  def quantity_actions
    @quantity_actions ||= income.quantity_actions
  end

  def unselected_transactions_exist?
    case activity
    when "trades" then cash_income.exists? || quantity_actions.exists?
    when "income" then trades.exists? || quantity_actions.exists?
    when "actions" then trades.exists? || cash_income.exists?
    end
  end

  def selected_scope
    { "trades" => trades, "income" => cash_income, "actions" => quantity_actions }.fetch(activity)
  end
end
