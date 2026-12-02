import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "results"]

  close() {
    this.resultsTarget.remove()
    this.inputTarget.value = ""
    this.inputTarget.focus()
  }
}
