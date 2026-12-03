import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [
    "panel", "projectForm", "result", "resultMessage", "resultTitle", "save", "sourceForm", "status", "submit", "toggle"
  ]

  connect() {
    this.connected = true
    this.requestSequence = 0
    this.processing = false
    if (this.hasSourceFormTarget) this.sourceFormTarget.dataset.sagasuConnectReady = "true"
  }

  disconnect() {
    this.connected = false
    this.requestSequence += 1
    this.abortController?.abort()
    this.abortController = null
    this.restoreControls()
    if (this.hasSourceFormTarget) delete this.sourceFormTarget.dataset.sagasuConnectReady
  }

  beforeCache() {
    if (!this.processing) return

    this.abortController?.abort()
    this.abortController = null
    this.requestSequence += 1
    this.restoreControls()
    this.clearStatus()
    this.panelTarget.classList.remove("collapsing")
    this.panelTarget.classList.add("show")
    this.panelTarget.style.removeProperty("height")
    this.toggleTarget.setAttribute("aria-expanded", "true")
  }

  async fill(event) {
    event.preventDefault()
    if (this.processing || this.submitTarget.disabled) return

    const form = event.currentTarget
    if (event.type === "sagasu-connect:submit" && !this.acceptTransferredSource(form)) return

    const requestBody = new FormData(form)
    const requestId = ++this.requestSequence
    const activityId = `smart-fill-${requestId}-${Date.now()}`
    this.abortController = new AbortController()
    this.beginProcessing(activityId)

    try {
      const response = await fetch(form.action, {
        method: "POST",
        headers: { Accept: "application/json" },
        body: requestBody,
        signal: this.abortController.signal
      })
      const result = await response.json()
      if (!this.currentRequest(requestId)) return

      if (!response.ok) {
        this.failProcessing(activityId, result.error || "Smart Fill couldn’t complete the request. Try again.")
        return
      }

      const count = this.fillEmptyFields(result.fields)
      this.completeProcessing(activityId, count)
    } catch (error) {
      if (!this.currentRequest(requestId) || error.name === "AbortError") return

      this.failProcessing(activityId, "Smart Fill couldn’t complete the request. Try again.")
    } finally {
      if (this.currentRequest(requestId)) {
        this.abortController = null
        this.restoreControls()
      }
    }
  }

  beginProcessing(activityId) {
    this.processing = true
    this.submitWasDisabled = this.submitTarget.disabled
    this.saveWasDisabled = this.saveTarget.disabled
    this.submitTarget.disabled = true
    this.saveTarget.disabled = true
    this.hideResult()
    this.clearStatus()
    this.collapsePanel()
    this.dispatchActivity("start", activityId)
  }

  completeProcessing(activityId, count) {
    this.dispatchActivity("finish", activityId)
    this.clearStatus()
    this.resultTarget.classList.toggle("alert-success", count > 0)
    this.resultTarget.classList.toggle("alert-warning", count === 0)
    this.resultTitleTarget.textContent = count > 0
      ? "Your project is ready for review."
      : "No new project details were found."
    this.resultMessageTarget.textContent = count > 0
      ? `${count} ${count === 1 ? "field" : "fields"} filled. Review the details before saving.`
      : "Your existing information was preserved. Review the source text and try again if needed."
    this.resultTarget.hidden = false
  }

  failProcessing(activityId, message) {
    this.dispatchActivity("cancel", activityId)
    this.hideResult()
    this.statusTarget.textContent = message
    this.statusTarget.classList.add("text-danger", "fw-semibold")
    this.expandPanel()
  }

  restoreControls() {
    if (!this.processing) return

    this.processing = false
    if (this.hasSubmitTarget) this.submitTarget.disabled = Boolean(this.submitWasDisabled)
    if (this.hasSaveTarget) this.saveTarget.disabled = Boolean(this.saveWasDisabled)
  }

  currentRequest(requestId) {
    return this.connected && requestId === this.requestSequence
  }

  dispatchActivity(state, activityId) {
    this.sourceFormTarget.dispatchEvent(new CustomEvent(`smart-fill:activity-${state}`, {
      bubbles: true,
      detail: { activityId }
    }))
  }

  collapsePanel() {
    this.withCollapse(component => component.hide())
  }

  expandPanel() {
    const expanded = this.withCollapse(component => component.show())
    if (expanded) return

    this.panelTarget.classList.remove("collapsing")
    this.panelTarget.classList.add("show")
    this.panelTarget.style.removeProperty("height")
    this.toggleTarget.setAttribute("aria-expanded", "true")
  }

  withCollapse(callback) {
    const Collapse = window.bootstrap?.Collapse
    if (typeof Collapse?.getOrCreateInstance !== "function") return false

    try {
      callback(Collapse.getOrCreateInstance(this.panelTarget, { toggle: false }))
      return true
    } catch {
      return false
    }
  }

  clearStatus() {
    this.statusTarget.textContent = ""
    this.statusTarget.classList.remove("text-danger", "fw-semibold")
  }

  hideResult() {
    this.resultTarget.hidden = true
    this.resultTarget.classList.remove("alert-success", "alert-warning")
    this.resultTitleTarget.textContent = ""
    this.resultMessageTarget.textContent = ""
  }

  acceptTransferredSource(form) {
    const transferId = form.dataset.sagasuConnectAcceptedTransferId
    const source = form.elements.namedItem("smart_fill_text")
    const validTransferId = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(transferId || "")
    const withinLimit = source && Array.from(source.value).length <= Number(source.maxLength)

    if (!validTransferId || !source?.value.trim() || !withinLimit) {
      this.statusTarget.textContent = "Sagasu Connect couldn’t provide a valid Smart Fill source. Capture the requirement again."
      return false
    }
    if (form.dataset.sagasuConnectProcessedTransferId === transferId) return false
    if (form.dataset.sagasuConnectProcessedTransferId) {
      this.statusTarget.textContent = "This Smart Fill form already accepted a Sagasu Connect transfer. Open a new project form to try again."
      return false
    }

    form.dataset.sagasuConnectProcessedTransferId = transferId
    return true
  }

  fillEmptyFields(fields) {
    let count = 0
    for (const [name, value] of Object.entries(fields)) {
      const input = this.projectFormTarget.elements.namedItem(`project[${name}]`) ||
        this.projectFormTarget.elements.namedItem(name)
      if (!input || input.value.trim() !== "") continue

      input.value = value
      if (input.value !== "") {
        count++
        if (name === "materials_text") input.closest("details")?.setAttribute("open", "")
      }
    }
    return count
  }
}
