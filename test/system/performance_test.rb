require "application_system_test_case"

class PerformanceTest < ApplicationSystemTestCase
  setup do
    # Privacy mode removes the chart tabs, including the disabled Asset types tab.
    toggle = find("form[action='#{money_visibility_path}'] button[aria-pressed]")
    toggle.click if toggle["aria-pressed"] == "true"
    assert_button "Hide monetary values"
  end

  test "selects a reporting period and shows performance" do
    Trade.where(user: User.owner).delete_all
    from = Date.current - 1.week
    instrument = Instrument.create!(ticker: "SYPR", exchange: "BVMF", name: "System performance stock", currency: "BRL")
    create_trade(instrument:, traded_on: from)
    create_trade(instrument:, traded_on: Date.current)
    create_daily_close(instrument:, date: from, close_price: "10")
    create_daily_close(instrument:, date: Date.current, close_price: "11")
    Performance::ObservationBuilder.new(user: User.owner).call(from: Date.current - 1.month, to: Date.current)

    visit performance_path

    assert_text "How the pack is doing."
    assert_text "R$22,00"
    assert_selector "canvas[data-performance-chart-target='canvas']"
    assert_selector "th", text: "Net invested", visible: false

    click_button "Hide monetary values"

    assert_button "Show monetary values"
    assert_no_text "R$22,00"
    chart_values = page.evaluate_script(<<~JS)
      JSON.parse(document.querySelector("[data-controller='performance-chart']").dataset.performanceChartDataValue)
    JS
    %w[values invested_values formatted_values formatted_invested_values].each do |key|
      assert chart_values.fetch(key).all?(&:nil?)
    end
    chart_roles = page.evaluate_script(<<~JS)
      window.Stimulus.getControllerForElementAndIdentifier(
        document.querySelector("[data-controller='performance-chart']"), "performance-chart"
      ).chart.data.datasets.map((dataset) => dataset.role)
    JS
    assert_not_includes chart_roles, "portfolio-value"
    assert_not_includes chart_roles, "invested-value"

    click_on "Week"
    assert_current_path performance_path(period: "week")
    assert_text "20.00%"
  end

  test "shows the global all-cap benchmark in the performance legend" do
    Trade.where(user: User.owner).delete_all
    MarketBenchmarkObservation.delete_all
    MarketBenchmark.delete_all
    from = Date.current - 1.week
    instrument = Instrument.create!(ticker: "GLOB", exchange: "BVMF", name: "Global benchmark holding", currency: "BRL")
    create_trade(instrument:, traded_on: from)
    create_trade(instrument:, traded_on: Date.current)
    create_daily_close(instrument:, date: from, close_price: "10")
    create_daily_close(instrument:, date: Date.current, close_price: "11")
    benchmark = MarketBenchmark.create!(identifier: "ACWI_IMI_NET", name: "MSCI ACWI IMI (Net Total Return proxy)",
      kind: :total_return, currency: "USD", provider: "yahoo_finance", provider_identifier: "IMID.L",
      return_convention: :net)
    benchmark.observations.create!(observed_on: from, value: "100", currency: "USD", provider: "yahoo_finance", observed_at: Time.current)
    benchmark.observations.create!(observed_on: Date.current, value: "105", currency: "USD", provider: "yahoo_finance", observed_at: Time.current)
    [ [ from, "5" ], [ Date.current, "5.5" ] ].each do |date, rate|
      HistoricalExchangeRate.create!(base_currency: "USD", quote_currency: "BRL", rate_date: date, rate:,
        provider: "yahoo_finance_fx", observed_at: Time.current, fetched_at: Time.current)
    end
    Performance::ObservationBuilder.new(user: User.owner).call(from:, to: Date.current)

    visit performance_path(period: "week")
    click_on "Performance"

    labels = page.evaluate_script(<<~JS)
      (() => {
        const element = document.querySelector("[data-controller='performance-chart']")
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "performance-chart")
        return controller.chart.data.datasets.map((dataset) => dataset.label)
      })()
    JS
    assert_includes labels, "MSCI ACWI IMI (Net Total Return proxy)"
  end

  test "compares registered asset types with the portfolio return" do
    Trade.where(user: User.owner).delete_all
    MarketBenchmarkObservation.delete_all
    MarketBenchmark.delete_all
    from = Date.current - 1.week
    stock = Instrument.create!(ticker: "ATST", exchange: "BVMF", name: "Asset type stock", currency: "BRL", asset_type: :stock)
    bond = Instrument.create!(ticker: "ATBD", exchange: "BVMF", name: "Asset type bond", currency: "BRL", asset_type: :bond)
    create_trade(instrument: stock, traded_on: from, unit_price: "100")
    create_trade(instrument: bond, traded_on: from, unit_price: "200")
    create_daily_close(instrument: stock, date: from, close_price: "100")
    create_daily_close(instrument: stock, date: Date.current, close_price: "110")
    create_daily_close(instrument: bond, date: from, close_price: "200")
    create_daily_close(instrument: bond, date: Date.current, close_price: "210")
    benchmark = MarketBenchmark.create!(identifier: "IBOV", name: "Ibovespa", kind: :price,
      currency: "BRL", provider: "bacen", provider_identifier: "IBOV")
    benchmark.observations.create!(observed_on: from, value: "100", currency: "BRL", provider: "bacen", observed_at: Time.current)
    benchmark.observations.create!(observed_on: Date.current, value: "105", currency: "BRL", provider: "bacen", observed_at: Time.current)
    Performance::ObservationBuilder.new(user: User.owner, instrument: stock, reporting_currency: "BRL").call(from:, to: Date.current)
    Performance::ObservationBuilder.new(user: User.owner, instrument: bond, reporting_currency: "BRL").call(from:, to: Date.current)
    Performance::ObservationBuilder.new(user: User.owner).call(from:, to: Date.current)

    visit performance_path(period: "week")
    click_on "Asset types"

    assert_equal(
      { "period" => "week", "chart" => "asset" },
      Rack::Utils.parse_query(URI.parse(page.current_url).query)
    )
    assert_selector "button[data-performance-chart-mode-param='asset'][aria-selected='true']"
    chart_state = page.evaluate_script(<<~JS)
      (() => {
        const element = document.querySelector("[data-controller='performance-chart']")
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "performance-chart")
        const labels = controller.chart.options.plugins.legend.labels.generateLabels(controller.chart).map((item) => item.text)
        return {
          labels,
          datasets: controller.chart.data.datasets.map((dataset, index) => ({
            label: dataset.label,
            visible: controller.chart.isDatasetVisible(index)
          }))
        }
      })()
    JS
    assert_includes chart_state.fetch("labels"), "Stock"
    assert_includes chart_state.fetch("labels"), "Bond"
    assert_includes chart_state.fetch("labels"), "Portfolio return"
    assert_includes chart_state.fetch("labels"), "Ibovespa"
    benchmark_state = chart_state.fetch("datasets").find { |dataset| dataset.fetch("label") == "Ibovespa" }
    assert_equal false, benchmark_state.fetch("visible")
    assert_selector "[data-performance-chart-target='legend'] button[aria-pressed='false']", text: "Ibovespa",
      visible: true
    assert_selector "[data-performance-chart-target='legend'] [data-performance-chart-legend-label].line-through",
      text: "Ibovespa"
    click_button "Ibovespa"
    assert_selector "[data-performance-chart-target='legend'] button[aria-pressed='true']", text: "Ibovespa",
      visible: true
    assert_no_selector "[data-performance-chart-target='legend'] [data-performance-chart-legend-label].line-through",
      text: "Ibovespa"
    revealed = page.evaluate_script(<<~JS)
      (() => {
        const element = document.querySelector("[data-controller='performance-chart']")
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "performance-chart")
        const item = controller.chart.data.datasets.findIndex((dataset) => dataset.label === "Ibovespa")
        return controller.chart.isDatasetVisible(item)
      })()
    JS
    assert_equal true, revealed
  end

  test "explains when asset type history is not available yet" do
    Trade.where(user: User.owner).delete_all
    from = Date.current - 1.week
    instrument = Instrument.create!(ticker: "ATWAIT", exchange: "BVMF", name: "Asset type pending", currency: "BRL")
    create_trade(instrument:, traded_on: from)
    create_daily_close(instrument:, date: from, close_price: "10")
    create_daily_close(instrument:, date: Date.current, close_price: "11")
    Performance::ObservationBuilder.new(user: User.owner).call(from:, to: Date.current)

    visit performance_path(period: "week", chart: "asset")

    assert_selector "button[data-performance-chart-mode-param='asset'][disabled]"
    assert_selector "button[data-performance-chart-mode-param='value'][aria-selected='true']"
    assert_nil Rack::Utils.parse_query(URI.parse(page.current_url).query)["chart"]
    assert_selector "#performance-chart-panel[aria-labelledby='performance-chart-tab-value']"
    assert_text "Asset type returns will appear after the underlying instrument histories are available."
  end

  test "shows a closed portfolio without requiring a current price" do
    Trade.where(user: User.owner).delete_all
    instrument = Instrument.create!(ticker: "SCLP", exchange: "BVMF", name: "Sold performance stock", currency: "BRL")
    create_trade(instrument:, traded_on: Date.current - 1.day, side: :buy)
    create_trade(instrument:, traded_on: Date.current, side: :sell)

    visit performance_path

    assert_text "How the pack is doing."
    assert_text "R$0,00"
    assert_no_text "Prices through"
  end

  test "recolors an existing chart without losing its data or selected view" do
    Trade.where(user: User.owner).delete_all
    from = Date.current - 1.week
    instrument = Instrument.create!(ticker: "THME", exchange: "BVMF", name: "Theme chart stock", currency: "BRL")
    create_trade(instrument:, traded_on: from)
    create_daily_close(instrument:, date: from, close_price: "10")
    create_daily_close(instrument:, date: Date.current, close_price: "11")
    Performance::ObservationBuilder.new(user: User.owner).call(from:, to: Date.current)
    visit root_path
    page.execute_script("localStorage.removeItem('caramelo.appearance')")
    visit performance_path
    select_appearance("light")
    click_button "Performance"

    before = chart_state
    select_appearance("dark")
    after = chart_state

    assert_equal before.fetch("data"), after.fetch("data")
    assert_equal before.fetch("hidden"), after.fetch("hidden")
    assert_not_equal before.fetch("colors"), after.fetch("colors")
  end

  test "shows historical data loading while a missing price is being backfilled" do
    Trade.where(user: User.owner).delete_all
    instrument = Instrument.create!(ticker: "WAIT", exchange: "BVMF", name: "Pending performance stock", currency: "BRL")
    trade = create_trade(instrument:, traded_on: Date.current - 1.month)
    HistoricalDataBackfill.create!(instrument:, currency: trade.currency, from_date: trade.traded_on)

    visit performance_path

    assert_text "Historical data is loading"
    assert_text "Check back shortly"
  end

  test "shows background progress before a performance range is materialized" do
    Trade.where(user: User.owner).delete_all
    instrument = Instrument.create!(ticker: "ASYNC", exchange: "BVMF", name: "Async performance stock", currency: "BRL")
    create_trade(instrument:, traded_on: Date.current - 1.month)
    create_daily_close(instrument:, date: Date.current - 1.month, close_price: "10")
    create_daily_close(instrument:, date: Date.current, close_price: "11")

    visit performance_path

    assert_text "Portfolio history is building"
    assert_text "preparing exact daily values in the background"
  end

  private

  def create_trade(instrument:, traded_on:, side: :buy, unit_price: "10")
    User.owner.trades.create!(
      instrument:, side:, traded_on:, quantity: 1, unit_price:, fees_cents: 0, currency: "BRL"
    )
  end

  def create_daily_close(instrument:, date:, close_price:)
    DailyClosingPrice.create!(
      instrument:, trading_date: date, close_price:, currency: "BRL", provider: "yahoo_finance", observed_at: Time.current
    )
  end

  def chart_state
    page.evaluate_script(<<~JS)
      (() => {
        const element = document.querySelector("[data-controller='performance-chart']")
        const chart = window.Stimulus.getControllerForElementAndIdentifier(element, "performance-chart").chart
        return {
          data: chart.data.datasets.map((dataset) => dataset.data),
          hidden: chart.data.datasets.map((_, index) => chart.isDatasetVisible(index)),
          colors: chart.data.datasets.map((dataset) => dataset.borderColor)
        }
      })()
    JS
  end

  def select_appearance(mode)
    page.execute_script("document.querySelector('[data-appearance-mode=\"#{mode}\"]').click()")
    assert_selector "html[data-appearance='#{mode}']", visible: :all
  end
end
