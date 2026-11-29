import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

const CHANNEL_NAME = "caramelo.money-visibility"

export default class extends Controller {
  connect() {
    this.channel = new BroadcastChannel(CHANNEL_NAME)
    this.channel.addEventListener("message", this.visibilityChanged)
    document.addEventListener("turbo:load", this.refreshCompleted)
  }

  disconnect() {
    this.channel?.removeEventListener("message", this.visibilityChanged)
    this.channel?.close()
    document.removeEventListener("turbo:load", this.refreshCompleted)
  }

  changed(event) {
    if (!event.detail.success) return

    Turbo.cache.clear()
    this.channel.postMessage("changed")
  }

  visibilityChanged = () => {
    Turbo.cache.clear()
    this.element.dataset.moneyVisibilityRefreshing = ""
    Turbo.renderStreamMessage('<turbo-stream action="refresh" method="morph" scroll="preserve"></turbo-stream>')
  }

  refreshCompleted = () => {
    delete this.element.dataset.moneyVisibilityRefreshing
  }
}
