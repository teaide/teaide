import { inputDevices, startRecording } from "./microphone.mjs";

// <x-chat-recorder> is the Chats composer's microphone (the approved microphone consent board): the first press asks
// which input to use, Allow once starts one recording, the microphone or Stop recording ends it, and the clip is told
// to the composer as a "chat-attached" event ({ name, media, data }) so it is previewed and sent like any attachment.
class ChatRecorder extends HTMLElement {
  #lifetime;
  #capture;
  #ticking;

  connectedCallback() {
    this.#lifetime = new AbortController();
    this.addEventListener("click", event => {
      const control = event.target.closest("button, cds-button");
      if (control?.hasAttribute("data-record")) {
        if (this.#capture) this.#capture.stop();
        else this.#open();
      }
      if (control?.hasAttribute("data-record-deny")) this.querySelector("dialog").close();
      if (control?.hasAttribute("data-record-allow")) this.#start();
      if (control?.hasAttribute("data-record-stop")) this.#capture?.stop();
    }, { signal: this.#lifetime.signal });
  }

  disconnectedCallback() {
    this.#lifetime.abort();
    this.#capture = undefined;
    clearInterval(this.#ticking);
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

  #recording(on) {
    this.querySelector("[data-record]").toggleAttribute("data-recording", on);
    const stop = this.querySelector("[data-record-stop]");
    if (stop) stop.hidden = !on;
    clearInterval(this.#ticking);
    if (!on) return;
    const began = Date.now();
    const tick = () => {
      const seconds = Math.floor((Date.now() - began) / 1000);
      this.#status(`Recording ${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")} · press the microphone again to stop`);
    };
    tick();
    this.#ticking = setInterval(tick, 1000);
  }

  #attach(file) {
    const reader = new FileReader();
    reader.addEventListener("load", () => {
      if (!this.isConnected) return;
      this.dispatchEvent(new CustomEvent("chat-attached", {
        bubbles: true,
        detail: { name: file.name, media: file.type.split(";")[0], data: String(reader.result) },
      }));
    }, { once: true });
    reader.readAsDataURL(file);
  }

  async #start() {
    const dialog = this.querySelector("dialog");
    if (!dialog.open) return;
    const selected = dialog.querySelector("select").selectedOptions[0];
    dialog.close();
    const record = this.querySelector("[data-record]");
    const { signal } = this.#lifetime;
    record.disabled = true;
    this.#status("Waiting for microphone access…");
    try {
      this.#capture = await startRecording({ id: selected.value, name: selected.text }, result => {
        if (signal.aborted) return;
        this.#capture = undefined;
        this.#recording(false);
        if (result.error) {
          this.#status(result.error);
          return;
        }
        this.#status("");
        this.#attach(result.file);
      }, signal);
      if (signal.aborted) return;
      record.disabled = false;
      this.#recording(true);
    } catch (error) {
      if (signal.aborted) return;
      record.disabled = false;
      this.#status(error.name === "NotAllowedError" ? "Microphone access declined." : error.message);
    }
  }
}

customElements.define("x-chat-recorder", ChatRecorder);
