import { inputDevices, startRecording } from "./microphone.mjs";

class ChatRecorder extends HTMLElement {
  #lifetime;
  #capture;
  #url;

  connectedCallback() {
    this.#lifetime = new AbortController();
    this.addEventListener("click", event => {
      const control = event.target.closest("button, cds-button");
      if (control?.hasAttribute("data-record")) this.#open();
      if (control?.hasAttribute("data-record-deny")) this.querySelector("dialog").close();
      if (control?.hasAttribute("data-record-allow")) this.#start();
      if (control?.hasAttribute("data-record-stop")) this.#capture?.stop();
    }, { signal: this.#lifetime.signal });
  }

  disconnectedCallback() {
    this.#lifetime.abort();
    this.#capture = undefined;
    this.#clearClip();
  }

  async #open() {
    const dialog = this.querySelector("dialog");
    if (dialog.open) return;
    const select = dialog.querySelector("select");
    select.replaceChildren(new Option("System default", ""));
    dialog.showModal();
    const inputs = await inputDevices();
    if (!dialog.open) return;
    select.replaceChildren(...inputs.map(input => new Option(input.name, input.id)));
  }

  #status(text) {
    const status = this.querySelector("[data-record-status]");
    status.textContent = text;
    status.hidden = !text;
  }

  #clearClip() {
    if (this.#url) URL.revokeObjectURL(this.#url);
    this.#url = undefined;
    const audio = this.querySelector("audio");
    if (audio) {
      audio.hidden = true;
      audio.removeAttribute("src");
    }
    const download = this.querySelector("[data-record-download]");
    if (download) download.hidden = true;
  }

  async #start() {
    const dialog = this.querySelector("dialog");
    if (!dialog.open) return;
    const selected = dialog.querySelector("select").selectedOptions[0];
    dialog.close();
    const record = this.querySelector("[data-record]");
    const stop = this.querySelector("[data-record-stop]");
    const { signal } = this.#lifetime;
    record.disabled = true;
    this.#status("Waiting for microphone access…");
    try {
      this.#capture = await startRecording({ id: selected.value, name: selected.text }, result => {
        if (signal.aborted) return;
        this.#capture = undefined;
        stop.hidden = true;
        record.disabled = false;
        if (result.error) {
          this.#status(result.error);
          return;
        }
        this.#url = URL.createObjectURL(result.file);
        const audio = this.querySelector("audio");
        audio.src = this.#url;
        audio.hidden = false;
        const download = this.querySelector("[data-record-download]");
        download.href = this.#url;
        download.download = result.file.name;
        download.hidden = false;
        this.#status("Recording ready.");
      }, signal);
      if (signal.aborted) return;
      this.#clearClip();
      stop.hidden = false;
      this.#status("Recording · " + this.#capture.name);
    } catch (error) {
      if (signal.aborted) return;
      record.disabled = false;
      this.#status(error.name === "NotAllowedError" ? "Microphone access declined." : error.message);
    }
  }
}

customElements.define("x-chat-recorder", ChatRecorder);
