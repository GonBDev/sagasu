import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { title: String, content: String }

  connect() {
    this.visible = false
    this.initializePopover()
  }

  initializePopover() {
    if (this.popover) return

    const Popover = window.bootstrap?.Popover

    if (!Popover) return

    this.popover = new Popover(this.element, {
      title: this.titleValue,
      content: this.contentValue,
      container: "body",
      placement: "auto",
      trigger: "manual",
      html: false,
      sanitize: true
    })
  }

  disconnect() {
    this.popover?.dispose()
  }

  show() {
    this.initializePopover()
    if (!this.popover) return

    this.popover.show()
    this.visible = true
    this.element.setAttribute("aria-expanded", "true")
  }

  hide() {
    if (!this.popover) return

    this.popover.hide()
    this.visible = false
    this.element.setAttribute("aria-expanded", "false")
  }

  leave() {
    if (document.activeElement !== this.element) this.hide()
  }

  close(event) {
    if (event.key === "Escape") this.hide()
  }
}
