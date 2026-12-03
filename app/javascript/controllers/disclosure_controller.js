import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "panel", "state"]
  static values = { state: String }

  initialize() {
    this.states = new Map()
  }

  toggle(event) {
    const key = event.params.key
    this.states.set(key, !this.expanded(key))
    this.sync(key)
  }

  buttonTargetConnected(button) {
    this.syncButton(button)
  }

  panelTargetConnected(panel) {
    panel.hidden = !this.expanded(panel.dataset.disclosureKey)
  }

  stateTargetConnected(state) {
    this.syncState(state)
  }

  stateValueChanged() {
    if (!this.states) return

    this.states.clear()
    new Set(this.buttonTargets.map(button => button.dataset.disclosureKey)).forEach(key => this.sync(key))
  }

  expanded(key) {
    if (this.states.has(key)) return this.states.get(key) === true

    return [...this.buttonTargets, ...this.panelTargets].some(element =>
      element.dataset.disclosureKey === key && element.dataset.disclosureDefaultExpanded === "true"
    )
  }

  sync(key) {
    this.buttonTargets
      .filter(button => button.dataset.disclosureKey === key)
      .forEach(button => this.syncButton(button))

    this.panelTargets
      .filter(panel => panel.dataset.disclosureKey === key)
      .forEach(panel => { panel.hidden = !this.expanded(key) })

    this.stateTargets
      .filter(state => state.dataset.disclosureKey === key)
      .forEach(state => this.syncState(state))
  }

  syncButton(button) {
    const expanded = this.expanded(button.dataset.disclosureKey)
    button.setAttribute("aria-expanded", String(expanded))
    button.classList.toggle("is-expanded", expanded)

    button.querySelectorAll("[data-disclosure-collapsed-label]")
      .forEach(label => { label.hidden = expanded })
    button.querySelectorAll("[data-disclosure-expanded-label]")
      .forEach(label => { label.hidden = !expanded })
  }

  syncState(state) {
    state.value = String(this.expanded(state.dataset.disclosureKey))
  }
}
