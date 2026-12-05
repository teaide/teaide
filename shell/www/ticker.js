// A widget's clock (Widget.every, Widget.onFrame): <x-ticker every="ms"> fires a "tick" event at most every `every`
// milliseconds, never faster than every 33 ms, on the screen's animation frames. It fires only while it is on screen:
// nothing while the page is hidden or the element is scrolled away or in a hidden dock, and it stops for good once
// the element leaves the document (the widget closed). The core holds back a tick that comes too soon, while the one
// before is still being taken, or for a widget no one sees, so a widget cannot burn the machine whatever a page sends.
customElements.define(
  "x-ticker",
  class extends HTMLElement {
    static observedAttributes = ["every"];
    static fastest = 33;

    connectedCallback() {
      this.style.display = "block";
      this.seen = false;
      this.last = 0;
      this.frame = 0;
      this.observer = new IntersectionObserver((entries) => {
        this.seen = entries.some((entry) => entry.isIntersecting);
        this.run();
      });
      this.observer.observe(this);
      this.shown = () => this.run();
      document.addEventListener("visibilitychange", this.shown);
    }

    disconnectedCallback() {
      cancelAnimationFrame(this.frame);
      this.frame = 0;
      this.observer?.disconnect();
      this.observer = null;
      document.removeEventListener("visibilitychange", this.shown);
    }

    connectedMoveCallback() {}

    attributeChangedCallback() {
      this.last = 0;
    }

    interval() {
      const asked = Number.parseInt(this.getAttribute("every") ?? "", 10);
      return Math.max(this.constructor.fastest, Number.isFinite(asked) ? asked : this.constructor.fastest);
    }

    run() {
      const running = this.isConnected && this.seen && !document.hidden;
      if (!running) {
        cancelAnimationFrame(this.frame);
        this.frame = 0;
        return;
      }
      if (this.frame) return;
      const step = (now) => {
        this.frame = 0;
        if (!(this.isConnected && this.seen && !document.hidden)) return;
        if (now - this.last >= this.interval()) {
          this.last = now;
          this.dispatchEvent(new CustomEvent("tick"));
        }
        this.frame = requestAnimationFrame(step);
      };
      this.frame = requestAnimationFrame(step);
    }
  },
);
