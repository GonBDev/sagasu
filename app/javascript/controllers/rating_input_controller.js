import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "option", "status"]

  connect() {
    this.sync()
  }

  sync() {
    const selected = this.inputTargets.find(input => input.checked)?.value
    const rating = Number(selected) || 0

    this.optionTargets.forEach(option => {
      option.classList.toggle("is-selected", Number(option.dataset.ratingValue) <= rating)
    })

    this.statusTarget.textContent = rating === 0
      ? "Not rated"
      : `${rating}/5 · ${this.labelFor(rating)}`
  }

  labelFor(rating) {
    return ["", "Very poor", "Poor", "Satisfactory", "Good", "Excellent"][rating]
  }
}
