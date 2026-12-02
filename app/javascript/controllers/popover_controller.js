import { Controller } from "@hotwired/stimulus"
import { Popover } from "bootstrap"

export default class extends Controller {
  static values = { title: String, content: String }

  connect() {
    this.visible = false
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
    this.popover.dispose()
  }

  show() {
    this.popover.show()
    this.visible = true
    this.element.setAttribute("aria-expanded", "true")
  }

  hide() {
    this.popover.hide()
    this.visible = false
    this.element.setAttribute("aria-expanded", "false")
  }

  leave() {
    this.hide() unless document.activeElement === this.element
  }

  close(event) {
    this.hide() if event.key === "Escape"
  }
}
