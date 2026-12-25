// <x-chat-dictation> is the microphone of the Chats composer and of widgets' recordings. Pressed in the composer it
// tells what this browser can hear with ("dictation-pressed": { ear: "speech" | "record" | "none", before, after }); the
// app answers with data-listen. "record" streams the microphone (data-input, else the system default) to the core as one
// take named data-take: "dictation-started" ({ take }) with the first sound, "dictation-chunk" ({ take, number, pcm },
// 16 kHz mono 16-bit PCM in base64) every half second, and "dictation-finished" ({ take, chunks }) once data-listen goes
// and the sound still on its way is in. "speech" runs the browser's recogniser ("dictation-heard": { final, interim });
// one whose service refuses is not offered again ("dictation-unserved"). Faults are "dictation-failed" ({ report }); a
// stop before the first sound is "dictation-ended". With data-inputs it lists the audio inputs the OS names
// ("dictation-inputs": { inputs: [{ id, name }] }).
const Recognition = globalThis.SpeechRecognition ?? globalThis.webkitSpeechRecognition;
const Context = globalThis.AudioContext ?? globalThis.webkitAudioContext;
const rate = 16000;
const every = 500;
let served = typeof Recognition === "function";

class ChatDictation extends HTMLElement {
  static observedAttributes = ["data-listen"];
  #lifetime;
  #running;

  connectedCallback() {
    this.#lifetime = new AbortController();
    this.addEventListener("click", event => {
      if (event.target.closest("[data-dictate]")) this.#pressed();
    }, { signal: this.#lifetime.signal });
    if (this.dataset.inputs !== undefined) navigator.mediaDevices?.enumerateDevices?.().then(found => this.#tell("dictation-inputs", { inputs: found.filter(each => each.kind === "audioinput" && each.label && !["default", "communications"].includes(each.deviceId)).map(each => ({ id: each.deviceId, name: each.label })) })).catch(() => {});
  }

  disconnectedCallback() {
    this.#lifetime.abort();
    this.#running?.cancel();
    this.#running = undefined;
  }

  attributeChangedCallback(_name, before, now) {
    if (before === now) return;
    this.#running?.stop();
    this.#running = now === "speech" ? this.#hear() : now === "record" ? this.#record() : undefined;
  }

  #tell(name, detail) {
    if (this.isConnected) this.dispatchEvent(new CustomEvent(name, { bubbles: true, detail }));
  }

  #pressed() {
    const fields = [...(this.closest(".ch-box")?.querySelectorAll("textarea") ?? [])];
    const field = fields.find(each => each.offsetParent !== null) ?? fields[0];
    const value = field?.value ?? "";
    const recordable = typeof navigator.mediaDevices?.getUserMedia === "function" && typeof Context === "function";
    this.#tell("dictation-pressed", {
      ear: served ? "speech" : recordable ? "record" : "none",
      before: value.slice(0, field?.selectionStart ?? value.length),
      after: value.slice(field?.selectionEnd ?? value.length),
    });
  }

  #hear() {
    const recognition = new Recognition();
    let over = false;
    let heard = false;
    recognition.lang = navigator.language;
    recognition.continuous = true;
    recognition.interimResults = true;
    recognition.addEventListener("result", event => {
      heard = true;
      const final = [];
      const interim = [];
      for (const result of event.results) (result.isFinal ? final : interim).push(result[0].transcript.trim());
      if (!over) this.#tell("dictation-heard", { final: final.filter(Boolean).join(" "), interim: interim.filter(Boolean).join(" ") });
    });
    recognition.addEventListener("error", event => {
      if (over || event.error === "no-speech" || event.error === "aborted") return;
      over = true;
      if (!heard && ["network", "service-not-allowed", "language-not-supported"].includes(event.error)) {
        served = false;
        this.#tell("dictation-unserved", {});
      } else {
        this.#tell("dictation-failed", { report: event.error === "not-allowed" ? "Microphone access declined." : `Dictation stopped: ${event.error}.` });
      }
    });
    recognition.addEventListener("end", () => {
      if (!over) this.#tell("dictation-ended", {});
      over = true;
    });
    recognition.start();
    return {
      stop() {
        over = true;
        recognition.stop();
      },
      cancel() {
        over = true;
        recognition.abort();
      },
    };
  }

  #record() {
    const take = this.dataset.take || (globalThis.crypto?.randomUUID?.() ?? `${Date.now()}-${Math.random().toString(36).slice(2)}`);
    let over = false;
    let opened = false;
    let release = () => {};
    let next = async () => {};
    let from = rate;
    let pending = new Float32Array(0);
    let offset = 0;
    let number = 0;
    let timer;
    const flush = () => {
      const step = from / rate;
      const count = Math.floor((pending.length - offset) / step);
      if (count < 1) return;
      const bytes = new DataView(new ArrayBuffer(count * 2));
      for (let index = 0; index < count; index++) {
        const start = Math.floor(offset + index * step);
        const end = Math.max(start + 1, Math.floor(offset + (index + 1) * step));
        let sum = 0;
        for (let at = start; at < end; at++) sum += pending[at] ?? 0;
        const sample = Math.max(-1, Math.min(1, sum / (end - start)));
        bytes.setInt16(index * 2, sample < 0 ? sample * 0x8000 : sample * 0x7fff, true);
      }
      const consumed = offset + count * step;
      pending = pending.slice(Math.floor(consumed));
      offset = consumed - Math.floor(consumed);
      const raw = new Uint8Array(bytes.buffer);
      let binary = "";
      for (let at = 0; at < raw.length; at += 0x8000) binary += String.fromCharCode(...raw.subarray(at, at + 0x8000));
      this.#tell("dictation-chunk", { take, number, pcm: btoa(binary) });
      number += 1;
    };
    const started = navigator.mediaDevices
      .getUserMedia({ audio: { deviceId: this.dataset.input ? { exact: this.dataset.input } : undefined, channelCount: 1, echoCancellation: true, noiseSuppression: true }, video: false })
      .then(stream => {
        const context = new Context();
        release = () => {
          clearInterval(timer);
          for (const track of stream.getTracks()) track.stop();
          context.close().catch(() => {});
        };
        if (over) return;
        from = context.sampleRate;
        const listener = context.createScriptProcessor(4096, 1, 1);
        listener.addEventListener("audioprocess", event => {
          pending = new Float32Array([...pending, ...event.inputBuffer.getChannelData(0)]);
          if (opened || over) return;
          opened = true;
          this.#tell("dictation-started", { take });
          timer = setInterval(flush, every);
        });
        next = () => Promise.race([new Promise(done => listener.addEventListener("audioprocess", done, { once: true })), new Promise(done => setTimeout(done, every))]);
        context.createMediaStreamSource(stream).connect(listener);
        listener.connect(context.destination);
      })
      .catch(error => {
        if (over) return;
        over = true;
        this.#tell("dictation-failed", { report: error?.name === "NotAllowedError" ? "Microphone access declined." : error?.message || "The microphone did not start." });
      });
    return {
      stop: () => {
        over = true;
        started.then(async () => {
          if (opened) await next().then(next);
          release();
          if (!opened) return this.#tell("dictation-ended", {});
          flush();
          this.#tell("dictation-finished", { take, chunks: number });
        });
      },
      cancel: () => {
        over = true;
        started.then(() => release());
      },
    };
  }
}

customElements.define("x-chat-dictation", ChatDictation);
