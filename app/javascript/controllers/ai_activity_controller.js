import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["form", "notification", "message", "announcement"]
  static values = {
    messages: Array,
    startAnnouncement: String,
    completionAnnouncement: String,
    interruptionAnnouncement: String
  }

  connect() {
    this.reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)")
    this.reset()
  }

  disconnect() {
    this.stopTimers()
  }

  start(event) {
    if (!this.ownsRequest(event)) return

    this.stopTimers()
    this.active = true
    this.messageIndex = 0
    this.messageTarget.classList.remove("is-changing")
    this.renderMessage()
    this.notificationTarget.hidden = false
    this.notificationTarget.removeAttribute("aria-hidden")
    this.announcementTarget.textContent = this.startAnnouncementValue
    this.messageTimer = window.setInterval(() => this.advanceMessage(), 3000)
  }

  finish(event) {
    if (!this.ownsRequest(event)) return

    this.hide(this.completionAnnouncementValue)
  }

  cancel() {
    if (!this.active) return

    this.hide(this.interruptionAnnouncementValue)
  }

  beforeCache() {
    this.reset()
  }

  advanceMessage() {
    this.messageIndex = (this.messageIndex + 1) % this.messagesValue.length

    if (this.reducedMotion.matches) {
      this.renderMessage()
      return
    }

    this.messageTarget.classList.add("is-changing")
    this.transitionTimer = window.setTimeout(() => {
      this.renderMessage()
      this.messageTarget.classList.remove("is-changing")
      this.transitionTimer = null
    }, 150)
  }

  renderMessage() {
    if (this.messagesValue.length === 0) return

    this.messageTarget.textContent = this.messagesValue[this.messageIndex]
  }

  ownsRequest(event) {
    return this.hasFormTarget && event.target === this.formTarget
  }

  hide(announcement) {
    this.stopTimers()
    this.active = false
    this.notificationTarget.hidden = true
    this.notificationTarget.setAttribute("aria-hidden", "true")
    this.messageTarget.classList.remove("is-changing")
    this.announcementTarget.textContent = announcement
  }

  reset() {
    this.stopTimers()
    this.active = false
    this.messageIndex = 0
    this.notificationTarget.hidden = true
    this.notificationTarget.setAttribute("aria-hidden", "true")
    this.messageTarget.classList.remove("is-changing")
    this.renderMessage()
    this.announcementTarget.textContent = ""
  }

  stopTimers() {
    if (this.messageTimer) window.clearInterval(this.messageTimer)
    if (this.transitionTimer) window.clearTimeout(this.transitionTimer)
    this.messageTimer = null
    this.transitionTimer = null
  }
}
