import { Controller } from "@hotwired/stimulus";

// Shows the chosen image file before it is uploaded.
export default class extends Controller {
  static targets = ["input", "image"];

  disconnect() {
    this.#revoke();
  }

  show() {
    const file = this.inputTarget.files[0];
    if (!file) return;

    this.#revoke();
    this.url = URL.createObjectURL(file);
    for (const image of this.imageTargets) image.src = this.url;
  }

  #revoke() {
    if (this.url) URL.revokeObjectURL(this.url);
  }
}
