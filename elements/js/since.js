// <x-since start="1795783043.5"> shows how long ago a moment of the core's clock was, in whole seconds, and keeps it
// current once a second while it is on the page: "14 s", "2 min 5 s", "1 h 3 min". Only its text changes. With
// kind="ago" it says it as a chat does, coarsely: "now", "5 min ago", "2 h ago", "yesterday", "3 d ago". kind="clock" says "0:42".
const said = (seconds) =>
  seconds < 60 ? `${seconds} s` : seconds < 3600 ? `${Math.floor(seconds / 60)} min ${seconds % 60} s` : `${Math.floor(seconds / 3600)} h ${Math.floor((seconds % 3600) / 60)} min`;
const ago = (seconds) =>
  seconds < 60 ? "now" : seconds < 3600 ? `${Math.floor(seconds / 60)} min ago` : seconds < 86400 ? `${Math.floor(seconds / 3600)} h ago` : seconds < 172800 ? "yesterday" : `${Math.floor(seconds / 86400)} d ago`;

class Since extends HTMLElement {
  static get observedAttributes() {
    return ["start", "kind"];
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
    const seconds = Math.max(0, Math.floor(Date.now() / 1000 - start));
    const text = { ago, clock: (all) => `${Math.floor(all / 60)}:${String(all % 60).padStart(2, "0")}` }[this.getAttribute("kind")]?.(seconds) ?? said(seconds);
    if (this.textContent !== text) this.textContent = text;
  }
}

if (!customElements.get("x-since")) customElements.define("x-since", Since);

// <x-overdue after="10" note="git has not answered for" start="1795783043.5"> stays empty until `after` seconds have
// passed since `start` (the core's clock; without it, since it came on the page), then says why a pending call still
// waits and how long: " · git has not answered for 12 s". Only its text changes.
class Overdue extends HTMLElement {
  connectedCallback() {
    this.shown = this.shown ?? Date.now() / 1000;
    this.tick();
    this.timer = setInterval(() => this.tick(), 1000);
  }
  disconnectedCallback() {
    clearInterval(this.timer);
  }
  tick() {
    const start = Number(this.getAttribute("start"));
    const seconds = Math.max(0, Math.floor(Date.now() / 1000 - (Number.isFinite(start) && start > 0 ? start : this.shown)));
    const due = seconds >= Number(this.getAttribute("after") ?? 10);
    const text = due ? ` · ${this.getAttribute("note") ?? "No answer for"} ${said(seconds)}` : "";
    this.toggleAttribute("data-overdue", due);
    if (this.textContent !== text) this.textContent = text;
  }
}

if (!customElements.get("x-overdue")) customElements.define("x-overdue", Overdue);
