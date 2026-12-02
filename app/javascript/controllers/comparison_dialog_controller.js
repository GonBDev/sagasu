import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dialog", "frame", "title", "back", "close"]

  connect() {
    this.history = []
    this.trigger = null
    this.focusContentAfterLoad = false
  }

  disconnect() {
    document.body.classList.remove("comparison-dialog-open")
  }

  open(event) {
    const url = event.currentTarget.href
    if (!url || typeof this.dialogTarget.showModal !== "function") return

    event.preventDefault()
    this.trigger = event.currentTarget
    this.history = [url]
    this.titleTarget.textContent = event.params.title || "Supplier details"
    this.updateBackControl()
    this.load(url)
    this.dialogTarget.showModal()
    document.body.classList.add("comparison-dialog-open")
    requestAnimationFrame(() => this.closeTarget.focus())
  }

  navigate(event) {
    event.preventDefault()
    const url = event.currentTarget.href
    if (!url) return

    this.history.push(url)
    this.focusContentAfterLoad = true
    this.updateBackControl()
    this.load(url)
  }

  back() {
    if (this.history.length < 2) return

    this.history.pop()
    this.focusContentAfterLoad = true
    this.updateBackControl()
    this.load(this.history.at(-1))
  }

  close() {
    this.dialogTarget.close()
  }

  cancel(event) {
    event.preventDefault()
    this.close()
  }

  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }

  closed() {
    document.body.classList.remove("comparison-dialog-open")
    this.frameTarget.removeAttribute("src")
    this.frameTarget.innerHTML = ""
    this.history = []
    this.updateBackControl()
    this.trigger?.focus()
    this.trigger = null
  }

  loaded() {
    this.frameTarget.removeAttribute("aria-busy")
    if (!this.focusContentAfterLoad) return

    this.frameTarget.querySelector("[data-comparison-dialog-content]")?.focus()
    this.focusContentAfterLoad = false
  }

  load(url) {
    this.frameTarget.setAttribute("aria-busy", "true")
    this.frameTarget.src = url
  }

  updateBackControl() {
    const available = this.history.length > 1
    this.backTarget.hidden = !available
    this.backTarget.disabled = !available
  }
}
