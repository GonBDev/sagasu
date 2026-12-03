import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["projectForm", "sourceForm", "submit", "status"]

  connect() {
    if (this.hasSourceFormTarget) this.sourceFormTarget.dataset.sagasuConnectReady = "true"
  }

  disconnect() {
    if (this.hasSourceFormTarget) delete this.sourceFormTarget.dataset.sagasuConnectReady
  }

  async fill(event) {
    event.preventDefault()
    if (this.submitTarget.disabled) return

    const form = event.currentTarget
    if (event.type === "sagasu-connect:submit" && !this.acceptTransferredSource(form)) return

    this.submitTarget.disabled = true
    this.statusTarget.textContent = "Reading the pasted text…"

    try {
      const response = await fetch(form.action, {
        method: "POST",
        headers: { Accept: "application/json" },
        body: new FormData(form)
      })
      const result = await response.json()
      if (!response.ok) {
        this.statusTarget.textContent = result.error
        return
      }

      const count = this.fillEmptyFields(result.fields)
      this.statusTarget.textContent = count > 0
        ? `Filled ${count} ${count === 1 ? "field" : "fields"}. Review the details before saving.`
        : "No matching details were found for the empty fields."
    } catch {
      this.statusTarget.textContent = "Smart Fill couldn’t complete the request. Try again."
    } finally {
      this.submitTarget.disabled = false
    }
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
    document.querySelector("#smart-fill-panel")?.classList.add("show")
    document.querySelector('[data-bs-target="#smart-fill-panel"]')?.setAttribute("aria-expanded", "true")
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
