import { Controller } from "@hotwired/stimulus";

// Prefills non-secret AI provider fields (active provider, base URL, model,
// context window, JSON mode) when an admin selects a quick-start preset card.
// Secrets/API keys are never touched; focus moves to the corresponding key
// field so the admin can paste their credential and save.
export default class extends Controller {
  static targets = [
    "openaiBaseUrl",
    "openaiModel",
    "openaiJsonMode",
    "contextWindow",
    "anthropicBaseUrl",
    "anthropicModel",
    "openaiToken",
    "anthropicToken",
    "vectorStoreProvider",
    "embeddingBaseUrl",
    "embeddingModel",
    "embeddingDimensions",
    "statusBanner",
  ];

  connect() {
    this.#bindVectorSyncListeners(true);
  }

  disconnect() {
    this.#bindVectorSyncListeners(false);
  }

  apply(event) {
    const button = event.currentTarget;
    const {
      provider,
      baseUrl,
      model,
      contextWindow,
      jsonMode,
      vectorStore,
      embeddingBaseUrl,
      embeddingModel,
      embeddingDimensions,
      label,
    } = button.dataset;

    if (provider) {
      this.#switchMainTab("providers");
      this.#switchProviderTab(provider);
    }

    if (provider === "anthropic") {
      this.#setField(this.anthropicBaseUrlTargets, baseUrl || "");
      this.#setField(this.anthropicModelTargets, model || "");
      if (contextWindow) this.#setField(this.contextWindowTargets, contextWindow);
      this.#syncPresetHiddenInputs(this.anthropicTokenTargets, {
        llm_provider: provider,
        vector_store_provider: vectorStore,
        embedding_uri_base: embeddingBaseUrl,
        embedding_model: embeddingModel,
        embedding_dimensions: embeddingDimensions,
      });
      this.#focusFirst(this.anthropicTokenTargets);
    } else {
      this.#setField(this.openaiBaseUrlTargets, baseUrl || "");
      this.#setField(this.openaiModelTargets, model || "");
      if (jsonMode !== undefined) {
        this.#setField(this.openaiJsonModeTargets, jsonMode);
      }
      if (contextWindow) {
        this.#setField(this.contextWindowTargets, contextWindow);
      }
      this.#syncPresetHiddenInputs(this.openaiTokenTargets, {
        llm_provider: provider || "openai",
        vector_store_provider: vectorStore,
        embedding_uri_base: embeddingBaseUrl,
        embedding_model: embeddingModel,
        embedding_dimensions: embeddingDimensions,
      });
      this.#focusFirst(this.openaiTokenTargets);
    }

    if (vectorStore !== undefined) {
      this.#setField(this.vectorStoreProviderTargets, vectorStore);
    }
    if (embeddingBaseUrl !== undefined) {
      this.#setField(this.embeddingBaseUrlTargets, embeddingBaseUrl);
    }
    if (embeddingModel !== undefined) {
      this.#setField(this.embeddingModelTargets, embeddingModel);
    }
    if (embeddingDimensions !== undefined) {
      this.#setField(this.embeddingDimensionsTargets, embeddingDimensions);
    }

    if (this.hasStatusBannerTarget && label) {
      this.statusBannerTarget.textContent = button.dataset.appliedMessage || label;
      this.statusBannerTarget.classList.remove("hidden");
    }
  }

  #switchMainTab(tabId) {
    const tabBtn = this.element.querySelector(
      `[role='tab'][data-id='${tabId}']`,
    );
    if (tabBtn && tabBtn.getAttribute("aria-selected") !== "true") {
      tabBtn.click();
    }
  }

  #switchProviderTab(provider) {
    const providerRoot = this.element.querySelector("[data-controller~='provider-settings']");
    if (!providerRoot) return;

    const segment = providerRoot.querySelector(
      `[data-provider-settings-target='segment'][data-provider='${provider}']`,
    );
    if (segment?.disabled) return;

    // Update the Stimulus value directly so the panel switches without triggering
    // an immediate form submit + Turbo redirect before the admin pastes a key.
    providerRoot.dataset.providerSettingsActiveValue = provider;
  }

  #syncPresetHiddenInputs(tokenTargets, valuesByField) {
    const tokenInput = tokenTargets.find((input) => !input.disabled);
    const form = tokenInput?.closest("form");
    if (!form) return;

    const targetMap = {
      vector_store_provider: this.vectorStoreProviderTargets,
      embedding_uri_base: this.embeddingBaseUrlTargets,
      embedding_model: this.embeddingModelTargets,
      embedding_dimensions: this.embeddingDimensionsTargets,
    };

    Object.entries(valuesByField).forEach(([field, value]) => {
      if (value === undefined) return;
      const relatedTarget = targetMap[field]?.[0];
      if (relatedTarget?.disabled) return;
      if (field === "llm_provider") {
        const providerField = this.element.querySelector("[data-provider-settings-target='field']");
        if (providerField?.disabled) return;
      }

      const name = `setting[${field}]`;
      let hidden = form.querySelector(`input[type='hidden'][data-preset-sync='${field}']`);
      if (!hidden) {
        hidden = document.createElement("input");
        hidden.type = "hidden";
        hidden.name = name;
        hidden.dataset.presetSync = field;
        form.appendChild(hidden);
      }
      hidden.value = value;
    });
  }

  #bindVectorSyncListeners(attach) {
    const pairs = [
      ["vector_store_provider", this.vectorStoreProviderTargets],
      ["embedding_uri_base", this.embeddingBaseUrlTargets],
      ["embedding_model", this.embeddingModelTargets],
      ["embedding_dimensions", this.embeddingDimensionsTargets],
    ];

    this.boundSyncHandlers ||= [];
    if (!attach) {
      this.boundSyncHandlers.forEach(({ input, eventName, handler }) => {
        input.removeEventListener(eventName, handler);
      });
      this.boundSyncHandlers = [];
      return;
    }

    pairs.forEach(([field, targets]) => {
      targets.forEach((input) => {
        const eventName = input.tagName === "SELECT" ? "change" : "input";
        const handler = () => {
          this.element
            .querySelectorAll(`input[type='hidden'][data-preset-sync='${field}']`)
            .forEach((hidden) => {
              hidden.value = input.value;
            });
        };
        input.addEventListener(eventName, handler);
        this.boundSyncHandlers.push({ input, eventName, handler });
      });
    });
  }

  #setField(targets, value) {
    targets.forEach((input) => {
      if (input.disabled) return;
      input.value = value;
      input.dispatchEvent(new Event("input", { bubbles: true }));
    });
  }

  #focusFirst(targets) {
    const target = targets.find((input) => !input.disabled);
    if (!target) return;

    target.scrollIntoView({ behavior: "smooth", block: "center" });
    target.focus();
  }
}
