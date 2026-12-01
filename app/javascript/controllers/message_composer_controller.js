import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "submit"]

  keydown(event) {
    if (event.key !== "Enter" || event.shiftKey || event.isComposing) return

    event.preventDefault()
    this.element.requestSubmit()
  }

  submit(event) {
    if (!this.inputTarget.value.trim()) {
      event.preventDefault()
      this.inputTarget.focus()
      return
    }

    this.submitTarget.disabled = true
  }
}
