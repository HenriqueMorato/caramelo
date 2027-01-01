require "application_system_test_case"

class PrivacyTest < ApplicationSystemTestCase
  setup do
    page.current_window.resize_to(1280, 900)
  end

  test "back navigation cannot restore money shown before privacy was enabled" do
    visit transactions_path

    assert_text "$611.20"
    click_on "Positions"
    assert_current_path positions_path
    click_button "Hide monetary values"

    assert_button "Show monetary values"
    assert_current_path positions_path
    page.go_back

    assert_text "The trail behind the pack."
    assert_current_path transactions_path
    assert_text ApplicationHelper::MONEY_MASK
    assert_no_text "$611.20"
    page.go_forward
    assert_current_path positions_path
    assert_text ApplicationHelper::MONEY_MASK
    assert_no_text "$611.60"
  end

  test "hides values without changing the selected URL state" do
    visit transactions_path(activity: "trades")
    assert_current_path transactions_path(activity: "trades"), ignore_query: false
    assert_text "$611.20"
    page.execute_script("window.scrollTo(0, 100)")
    scroll_position = page.evaluate_script("window.scrollY")

    click_button "Hide monetary values"

    assert_button "Show monetary values"
    assert_current_path transactions_path(activity: "trades"), ignore_query: false
    assert_equal scroll_position, page.evaluate_script("window.scrollY")
    assert_text ApplicationHelper::MONEY_MASK
    assert_no_text "$611.20"
  end

  test "conceals the current tab as soon as hiding starts" do
    visit transactions_path
    assert_text "$611.20"
    page.execute_script(<<~JS)
      const originalFetch = window.fetch.bind(window)
      window.__holdPrivacySubmission = true
      window.fetch = async (...args) => {
        const url = new URL(typeof args[0] === "string" ? args[0] : args[0].url, window.location.href)
        if (url.pathname === "/money_visibility" && window.__holdPrivacySubmission) {
          window.__holdPrivacySubmission = false
          document.documentElement.dataset.privacySubmissionHeld = ""
          await new Promise(resolve => window.__releasePrivacySubmission = resolve)
        }
        return originalFetch(...args)
      }
      document.querySelector('form[action="/money_visibility"] button').click()
    JS

    assert_selector "html[data-privacy-submission-held]"
    assert_selector "html[data-money-visibility-masking]"
    assert_equal "visible", page.evaluate_script("getComputedStyle(document.body).visibility")
    assert_text ApplicationHelper::MONEY_MASK
    assert_no_text "$611.20"
    assert_equal "true", page.evaluate_script('document.querySelector("[data-money-visibility-value]").getAttribute("aria-hidden")')
    assert_selector ".sr-only", text: "Monetary value hidden", visible: false

    page.execute_script("window.__releasePrivacySubmission()")
    assert_button "Show monetary values"
    assert_no_text "$611.20"
  end

  test "an already-open tab refreshes without showing stale values" do
    visit positions_path
    original_window = current_window
    money_window = open_new_window

    within_window money_window do
      visit transactions_path
      assert_text "$611.20"
    end

    within_window original_window do
      click_button "Hide monetary values"
    end

    within_window money_window do
      assert_text ApplicationHelper::MONEY_MASK
      assert_no_text "$611.20"
      assert_no_selector "html[data-money-visibility-masking]"
    end
  ensure
    money_window&.close
  end

  test "keeps other tabs concealed and offers retry after a failed refresh" do
    visit positions_path
    original_window = current_window
    money_window = open_new_window

    within_window money_window do
      visit transactions_path
      assert_text "$611.20"
    end

    within_window original_window do
      click_button "Hide monetary values"
      assert_button "Show monetary values"
    end

    within_window money_window do
      assert_text ApplicationHelper::MONEY_MASK
      assert_no_text "$611.20"
      assert_no_selector "html[data-money-visibility-masking]"
      page.execute_script(<<~JS)
        window.__forcePrivacyRefreshFailure = true
        document.addEventListener("turbo:before-fetch-response", event => {
          if (!window.__forcePrivacyRefreshFailure) return
          window.__forcePrivacyRefreshFailure = false
          Object.defineProperties(event.detail.fetchResponse, {
            succeeded: { value: false },
            statusCode: { value: 503 },
            serverError: { value: true }
          })
        }, { capture: true, once: true })
      JS
    end

    within_window original_window do
      page.execute_script('new BroadcastChannel("caramelo.money-visibility").postMessage("changed")')
    end

    within_window money_window do
      assert_selector "html[data-money-visibility-refresh-failed]"
      assert_text "Privacy settings could not be refreshed. Retry to continue."
      assert_equal "visible", page.evaluate_script("getComputedStyle(document.body).visibility")
      click_button "Retry"
      assert_button "Show monetary values"
      assert_no_text "$611.20"
      assert_no_selector "html[data-money-visibility-masking]"
    end

    # The synthetic broadcast also refreshes the original tab, which can outlive the retry.
    within_window original_window do
      assert_no_selector "html[data-money-visibility-masking]"
    end
  ensure
    money_window&.close
  end

  test "refreshes again when a tab has an older visit in flight" do
    visit transactions_path
    click_button "Show monetary values" if has_button?("Show monetary values")
    assert_text "$611.20"

    original_window = current_window
    money_window = open_new_window

    within_window money_window do
      visit transactions_path
      assert_text "$611.20"
      page.execute_script(<<~JS)
        const originalFetch = window.fetch.bind(window)
        window.__holdNextPositionResponse = true
        window.fetch = async (...args) => {
          const response = await originalFetch(...args)
          const url = new URL(typeof args[0] === "string" ? args[0] : args[0].url, window.location.href)
          if (url.pathname === "/positions" && window.__holdNextPositionResponse) {
            window.__holdNextPositionResponse = false
            document.documentElement.dataset.staleResponseHeld = ""
            await new Promise(resolve => window.__releaseStaleResponse = resolve)
          }
          return response
        }
        document.querySelector('a[href="/positions"]').click()
      JS
      assert_selector "html[data-stale-response-held]"
    end

    within_window original_window do
      click_button "Hide monetary values"
      assert_button "Show monetary values"
    end

    within_window money_window do
      assert_selector "html[data-money-visibility-masking]"
      assert_equal "visible", page.evaluate_script("getComputedStyle(document.body).visibility")
      assert_equal ApplicationHelper::MONEY_MASK, page.evaluate_script('document.querySelector("[data-money-visibility-value]").textContent')
      page.execute_script("window.__releaseStaleResponse()")
      assert_button "Show monetary values"
      assert_no_text "$611.60"
      assert_no_text "$1,529.00"
    end
  ensure
    money_window&.close
  end
end
