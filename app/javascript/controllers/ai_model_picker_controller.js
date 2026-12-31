import { Controller } from "@hotwired/stimulus";

// Fills the model text field from a dropdown of suggestions. The list starts
// with built-in ids for the vendor behind the base URL; "refresh" replaces it
// with the server's own list, which is read with the saved URL and key.
export default class extends Controller {
  static targets = ["select", "status", "button"];
  static values = {
    url: String,
    field: String,
    baseUrlField: String,
    savedBaseUrl: String,
    suggestions: Object,
    defaultVendor: String,
    messages: Object,
  };

  connect() {
    this.baseUrlInput = this.#input(this.baseUrlFieldValue);
    this.showSuggestions = this.showSuggestions.bind(this);
    this.baseUrlInput?.addEventListener("input", this.showSuggestions);
    this.showSuggestions();
  }

  disconnect() {
    this.baseUrlInput?.removeEventListener("input", this.showSuggestions);
  }

  showSuggestions() {
    this.#fill(this.suggestionsValue[this.#vendor()] || []);
    this.statusTarget.textContent = "";
  }

  choose() {
    const input = this.#input(this.fieldValue);
    if (!input || !this.selectTarget.value) return;

    input.value = this.selectTarget.value;
    this.statusTarget.textContent = this.messagesValue.chosen;
  }

  async refresh() {
    const typed = this.baseUrlInput?.value.trim() || "";
    if (typed !== this.savedBaseUrlValue) {
      this.statusTarget.textContent = this.messagesValue.unsaved;
      return;
    }

    this.buttonTarget.disabled = true;
    this.statusTarget.textContent = this.messagesValue.loading;

    try {
      const response = await fetch(this.urlValue, {
        headers: { Accept: "application/json" },
      });
      const body = await response.json();

      if (response.ok) {
        this.#fill(body.models);
        this.statusTarget.textContent = this.messagesValue.loaded.replace(
          "__count__",
          body.models.length,
        );
      } else {
        this.statusTarget.textContent = body.error;
      }
    } catch {
      this.statusTarget.textContent = this.messagesValue.failed;
    } finally {
      this.buttonTarget.disabled = false;
    }
  }

  #vendor() {
    const url = this.baseUrlInput?.value.trim() || "";
    if (!url) return this.defaultVendorValue;
    if (url.includes("generativelanguage.googleapis.com")) return "gemini";
    if (url.includes("api.x.ai")) return "xai";
    if (url.includes("openrouter.ai")) return "openrouter";
    if (url.includes(":20128")) return "omniroute";
    if (url.includes(":11434")) return "ollama";
    return "other";
  }

  #fill(models) {
    const placeholder = this.selectTarget.options[0];
    this.selectTarget.replaceChildren(
      placeholder,
      ...models.map((model) => new Option(model, model)),
    );
    this.selectTarget.value = "";
  }

  #input(name) {
    return this.element.closest("form")?.querySelector(`[name='${name}']`);
  }
}
