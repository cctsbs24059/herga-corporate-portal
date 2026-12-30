import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["branch", "controls"]

  connect() {
    this.controlsTarget.hidden = false
  }

  expand() {
    this.branchTargets.forEach(branch => { branch.open = true })
  }

  collapse() {
    this.branchTargets.forEach(branch => { branch.open = false })
  }
}
