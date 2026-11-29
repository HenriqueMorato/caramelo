require "test_helper"

class TransactionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    CorporateAction.delete_all
    CorporateActionImport.delete_all
    @trade = trades(:owner_voo_buy)
    @income = create_income
  end

  test "lists owner trades and income together in reverse chronological order" do
    create_income(user: users(:one), institution: institutions(:other_owner), source_reference: "other")

    get transactions_url

    assert_response :success
    assert_select "h1", "The trail behind the pack."
    assert_select "details[data-testid='add-transaction-menu'] summary", text: /Add/
    assert_select "a[href='#{new_trade_path}']", text: /Trade/
    assert_select "a[href='#{new_corporate_action_path}']", text: /Income/
    assert_select "tr##{dom_id(@trade)}"
    assert_select "tr##{dom_id(@income)}" do
      assert_select "a[href=?]", instrument_path(@income.instrument), @income.instrument.name
      assert_select "a[href=?]", edit_corporate_action_path(@income), "Edit"
      assert_select "form[action=?] button", corporate_action_path(@income), "Delete"
    end
    assert_select "tr", text: /Other owner trade/, count: 0
    assert_equal [ dom_id(@income), dom_id(@trade) ], transaction_row_ids
    assert_select "[data-testid='corporate-action-import-review-banner']", count: 0
  end

  test "shows a review banner only when imported events are reviewable" do
    import = CorporateActionImport.create!(
      user: users(:owner), instrument: instruments(:petr4_bvmf), source: "yahoo_finance",
      source_reference: "banner-review", status: :pending, kind: :split,
      event_on: Date.current, ratio_numerator: 2, ratio_denominator: 1, currency: "BRL",
      normalized_data: {}, raw_payload: {}, warnings: []
    )

    get transactions_url

    assert_response :success
    assert_select "[data-testid='corporate-action-import-review-banner']" do
      assert_select "h2", "Imported market events need review"
      assert_select "a[href='#{corporate_action_imports_path}']", text: "Review imports"
      assert_select "p", text: /1 imported market event is waiting/
    end

    import.update!(status: :ignored)
    get transactions_url

    assert_select "[data-testid='corporate-action-import-review-banner']", count: 0
  end

  test "filters the combined history through URL-backed activity links" do
    get transactions_url(activity: "trades")

    assert_response :success
    assert_select "a[aria-current='page']", "Trades"
    assert_select "tr##{dom_id(@trade)}"
    assert_select "tr##{dom_id(@income)}", count: 0

    get transactions_url(activity: "income")

    assert_response :success
    assert_select "a[aria-current='page']", "Income"
    assert_select "tr##{dom_id(@trade)}", count: 0
    assert_select "tr##{dom_id(@income)}"
  end

  test "paginates the history and preserves the selected filter in Turbo links" do
    create_pagination_trades

    get transactions_url

    assert_response :success
    assert_select "turbo-frame#transaction-history[data-turbo-action='advance']"
    assert_select "#transaction-history tbody > tr", count: 50
    assert_select "#transaction-history [role='status'][aria-live='polite']", text: "Showing 1–50 of 52 activities"
    assert_select "#transaction-history nav[aria-label='Activity pages']" do
      assert_select "a[href*='page=2'][data-turbo-frame='transaction-history']"
    end

    get transactions_url(activity: "trades")

    assert_response :success
    assert_select "#transaction-history a[href*='activity=trades'][href*='page=2'][data-turbo-frame='transaction-history']"

    get transactions_url(activity: "trades", page: 2)

    assert_response :success
    assert_select "#transaction-history a[aria-current='page']", "2"
    assert_select "#transaction-history tbody > tr", count: 1
    assert_equal [ dom_id(Trade.find_by!(slug: "pagination-trade-0")) ], transaction_row_ids
    assert_select "#transaction-history [role='status'][aria-live='polite']", text: "Showing 51–51 of 51 activities"
  end

  test "redirects an out-of-range page to the last page" do
    create_pagination_trades

    get transactions_url(page: 999)

    assert_redirected_to transactions_url(page: 2)

    follow_redirect!

    assert_response :success
    assert_select "#transaction-history tbody > tr", count: 2
    assert_equal [
      dom_id(Trade.find_by!(slug: "pagination-trade-1")),
      dom_id(Trade.find_by!(slug: "pagination-trade-0"))
    ], transaction_row_ids
  end

  test "keeps filters visible when the selected activity has no matches" do
    CorporateAction.delete_all

    get transactions_url(activity: "income")

    assert_response :success
    assert_select "a[aria-current='page']", "Income"
    assert_select "tbody td", "No activity matches this filter."
  end

  test "ignores an unsupported activity filter" do
    get transactions_url(activity: "interest")

    assert_response :success
    assert_select "tr##{dom_id(@trade)}"
    assert_select "tr##{dom_id(@income)}"
    assert_select "a[aria-current='page'][href='#{transactions_path}']", "All"
  end

  test "renders one empty state when there are no trades or income" do
    Trade.where(user: User.owner).delete_all
    CorporateAction.where(user: User.owner).delete_all

    get transactions_url

    assert_response :success
    assert_select "p", "No activity yet"
    assert_select "details[data-testid='add-transaction-menu'] summary", text: /Add/
  end

  test "does not expose a separate income index route" do
    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path("/income")
    end
  end

  private

  def transaction_row_ids
    response.parsed_body.css("tbody > tr").filter_map { |row| row["id"] }
  end

  def create_pagination_trades
    timestamp = Time.current
    Trade.insert_all!(50.times.map do |index|
      {
        user_id: users(:owner).id,
        instrument_id: @trade.instrument_id,
        institution_id: @trade.institution_id,
        side: "buy",
        traded_on: Date.new(2025, 1, 1),
        quantity: 1,
        unit_price: 10,
        fees_cents: 0,
        currency: @trade.currency,
        notes: nil,
        created_at: timestamp,
        updated_at: timestamp,
        slug: "pagination-trade-#{index}"
      }
    end)
  end

  def create_income(user: users(:owner), institution: institutions(:owner_xp), source_reference: nil)
    CorporateAction.create!(
      user:, instrument: instruments(:petr4_bvmf), institution:, kind: :dividend,
      status: :confirmed, paid_on: Date.new(2026, 8, 25), gross_amount_cents: 1_234,
      withholding_tax_cents: 185, net_amount_cents: 1_049, currency: "BRL",
      source: "manual", source_reference:
    )
  end
end
