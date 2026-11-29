import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

const CHANNEL_NAME = "caramelo.money-visibility"
const MONEY_MASK = "••••••"

export default class extends Controller {
  connect() {
    this.channel = new BroadcastChannel(CHANNEL_NAME)
    this.channel.addEventListener("message", this.visibilityChanged)
    document.addEventListener("turbo:before-visit", this.refreshVisitStarting)
    document.addEventListener("turbo:before-render", this.preserveRefreshNotice)
    document.addEventListener("turbo:before-fetch-response", this.refreshResponseReceived)
    document.addEventListener("turbo:fetch-request-error", this.refreshFetchFailed)
    document.addEventListener("turbo:load", this.refreshCompleted)
  }

  disconnect() {
    this.channel?.removeEventListener("message", this.visibilityChanged)
    this.channel?.close()
    document.removeEventListener("turbo:before-visit", this.refreshVisitStarting)
    document.removeEventListener("turbo:before-render", this.preserveRefreshNotice)
    document.removeEventListener("turbo:before-fetch-response", this.refreshResponseReceived)
    document.removeEventListener("turbo:fetch-request-error", this.refreshFetchFailed)
    document.removeEventListener("turbo:load", this.refreshCompleted)
  }

  submissionStarted(event) {
    const hidden = event.target.querySelector('input[name="hidden"]')?.value
    if (hidden === "true") this.beginRefresh()
  }

  changed(event) {
    if (!event.detail.success) {
      if (this.refreshPending) {
        this.failedSubmissionForm = event.target
        this.showRefreshError()
      }
      return
    }

    this.failedSubmissionForm = null
    Turbo.cache.clear()
    this.channel.postMessage("changed")
  }

  visibilityChanged = () => {
    this.beginRefresh()
    this.requestPrivacyRefresh()
  }

  beginRefresh() {
    this.refreshPending = true
    this.refreshVisitStarted = false
    this.refreshFailed = false
    this.element.dataset.moneyVisibilityMasking = ""
    this.maskMoneyValues()
  }

  maskMoneyValues(root = document) {
    const values = root.querySelectorAll("[data-money-visibility-value]")
    values.forEach((value) => {
      if (value.hasAttribute("aria-hidden")) return

      value.textContent = MONEY_MASK
      value.setAttribute("aria-hidden", "true")
      const label = document.createElement("span")
      label.className = "sr-only"
      label.dataset.moneyVisibilityMaskLabel = ""
      label.textContent = value.dataset.moneyVisibilityHiddenLabel
      value.after(label)
    })
  }

  unmaskMoneyValues() {
    this.element.querySelectorAll('[data-money-visibility-value][aria-hidden="true"]').forEach((value) => value.removeAttribute("aria-hidden"))
    this.element.querySelectorAll("[data-money-visibility-mask-label]").forEach((label) => label.remove())
  }

  requestPrivacyRefresh() {
    this.refreshVisitStarted = false
    this.refreshFailed = false
    Turbo.cache.clear()
    Turbo.renderStreamMessage('<turbo-stream action="refresh" method="morph" scroll="preserve"></turbo-stream>')
  }

  refreshVisitStarting = () => {
    if (this.refreshPending) this.refreshVisitStarted = true
  }

  preserveRefreshNotice = (event) => {
    if (!this.refreshPending) return

    if (event.detail.newBody.querySelector("#money-visibility-refresh-notice")) return

    const notice = this.element.querySelector("#money-visibility-refresh-notice")
    if (notice) event.detail.newBody.prepend(notice.cloneNode(true))
  }

  refreshResponseReceived = (event) => {
    if (!this.refreshPending || !this.refreshVisitStarted) return
    if (!event.detail.fetchResponse.succeeded) this.refreshFailed = true
  }

  refreshFetchFailed = () => {
    if (this.refreshPending && this.refreshVisitStarted) this.showRefreshError()
  }

  refreshCompleted = () => {
    if (!this.refreshPending) return

    if (this.refreshFailed) {
      this.showRefreshError()
    } else if (!this.refreshVisitStarted) {
      queueMicrotask(() => {
        if (this.refreshPending && !this.refreshVisitStarted) this.requestPrivacyRefresh()
      })
    } else {
      this.refreshPending = false
      this.unmaskMoneyValues()
      delete this.element.dataset.moneyVisibilityMasking
      delete this.element.dataset.moneyVisibilityRefreshFailed
    }
  }

  showRefreshError() {
    this.refreshFailed = true
    this.element.dataset.moneyVisibilityRefreshFailed = ""
    const status = this.element.querySelector("[data-money-visibility-refresh-status]")
    if (status) status.textContent = status.dataset.errorMessage
  }

  retryRefresh() {
    this.element.removeAttribute("data-money-visibility-refresh-failed")
    const status = this.element.querySelector("[data-money-visibility-refresh-status]")
    if (status) status.textContent = status.dataset.refreshingMessage

    if (this.failedSubmissionForm?.isConnected) {
      const form = this.failedSubmissionForm
      this.failedSubmissionForm = null
      form.requestSubmit()
      return
    }

    this.requestPrivacyRefresh()
  }
}
