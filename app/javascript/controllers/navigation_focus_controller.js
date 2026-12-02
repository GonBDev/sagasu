import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  focusMainHeading() {
    const heading = document.querySelector("#main-content h1")
    if (!heading) return

    heading.setAttribute("tabindex", "-1")
    heading.focus({ preventScroll: true })
  }
}
