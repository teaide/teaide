// A clock that keeps itself (Widget.clock, Bar.waits): <x-clock until="ms"> reads the time left to that moment and
// moves every second while it is in the document; <x-clock left="seconds"> stands still.
customElements.define(
  "x-clock",
  class extends HTMLElement {
    static observedAttributes = ["until", "left"];

    connectedCallback() {
      this.read();
    }

    disconnectedCallback() {
      clearTimeout(this.next);
    }

    connectedMoveCallback() {}

    attributeChangedCallback() {
      if (this.isConnected) this.read();
    }

    read() {
      clearTimeout(this.next);
      const until = this.getAttribute("until");
      const rest = until === null ? Number(this.getAttribute("left") ?? 0) * 1000 : Number(until) - Date.now();
      const left = Math.max(0, Math.ceil(rest / 1000));
      const two = (value) => String(value).padStart(2, "0");
      const hours = Math.floor(left / 3600);
      const minutes = Math.floor((left % 3600) / 60);
      this.textContent = hours > 0 ? `${hours}:${two(minutes)}:${two(left % 60)}` : `${minutes}:${two(left % 60)}`;
      if (until !== null && left > 0) this.next = setTimeout(() => this.read(), ((rest - 1) % 1000) + 2);
    }
  },
);
