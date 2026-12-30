import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["forest", "kind", "parent", "status", "discovery"]

  connect() { this.refresh() }

  refresh() {
    if (this.hasParentTarget && this.hasForestTarget && this.hasKindTarget) {
      const child = this.kindTarget.value === "Child"
      const forest = this.forestTarget.value
      for (const option of this.parentTarget.options) {
        const allowed = !option.value || (child && option.dataset.forestId === forest)
        option.hidden = !allowed
        option.disabled = !allowed
        if (!allowed && option.selected) this.parentTarget.value = ""
      }
      this.parentTarget.disabled = !child
      this.parentTarget.required = child
    }
    if (this.hasStatusTarget && this.hasDiscoveryTarget) {
      const active = this.statusTarget.value === "Active"
      if (!active) this.discoveryTarget.checked = false
      this.discoveryTarget.disabled = !active
    }
  }
}
