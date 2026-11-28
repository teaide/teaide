// <x-since start="1795783043.5"> shows how long ago a moment of the core's clock was, in whole seconds, and keeps it
// current once a second while it is on the page: "14 s", "2 min 5 s", "1 h 3 min". Only its text changes.
const said = (seconds) =>
  seconds < 60 ? `${seconds} s` : seconds < 3600 ? `${Math.floor(seconds / 60)} min ${seconds % 60} s` : `${Math.floor(seconds / 3600)} h ${Math.floor((seconds % 3600) / 60)} min`;

class Since extends HTMLElement {
  static get observedAttributes() {
    return ["start"];
  }
  connectedCallback() {
    this.tick();
    this.timer = setInterval(() => this.tick(), 1000);
  }
  disconnectedCallback() {
    clearInterval(this.timer);
  }
  attributeChangedCallback() {
    this.tick();
  }
  tick() {
    const start = Number(this.getAttribute("start"));
    if (!Number.isFinite(start) || start <= 0) return;
    const text = said(Math.max(0, Math.floor(Date.now() / 1000 - start)));
    if (this.textContent !== text) this.textContent = text;
  }
}

if (!customElements.get("x-since")) customElements.define("x-since", Since);
