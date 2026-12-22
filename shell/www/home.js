// The home screen's own motion (Desktop.Home, shell/src/HomeScreen.elm, home.css), done here because it must follow the
// finger and not wait for Elm:
// - <x-pages page="N"> holds the pages side by side in a native horizontal scroll-snap strip, so a swipe or a trackpad
//   turns them as the platform does. Setting `page` scrolls to that page; when a swipe settles on another page it says
//   `pages-turned` {page}. ← and → turn the pages too while the focus is on the home screen itself (not in a field or
//   an app). The strip keeps its page when the window is resized.
// - Pressing and holding (500 ms, moving less than 10 px) a widget ([data-widget]) or the home indicator
//   ([data-hold]) tells that element `hold`, and the click that ends the press is swallowed: a widget's hold is Edit
//   home, the indicator's the app switcher. An upward swipe on the indicator opens the same switcher.
// - --hs-kb on .wb-home is the height the on-screen keyboard covers, so the composer of Chats stays above it.
(() => {
  const reduced = matchMedia("(prefers-reduced-motion: reduce)");

  customElements.define(
    "x-pages",
    class extends HTMLElement {
      set page(value) {
        const next = Number.isInteger(value) ? value : 0;
        const before = this.current;
        this.current = next;
        if (!this.isConnected) return;
        if (before === undefined) requestAnimationFrame(() => this.go(next, "instant"));
        else if (before !== next && this.shown() !== next) this.go(next, reduced.matches ? "instant" : "smooth");
      }
      get page() {
        return this.current ?? 0;
      }
      connectedCallback() {
        if (Object.hasOwn(this, "page")) {
          const early = this.page;
          delete this.page;
          this.page = early;
        }
        if (this.listening) return;
        this.listening = true;
        this.scrolled = () => {
          clearTimeout(this.settling);
          this.settling = setTimeout(() => this.settle(), TeaideHost.settleDelay);
        };
        this.keyed = (event) => this.key(event);
        this.resized = new ResizeObserver(() => this.go(this.page, "instant"));
        this.resized.observe(this);
        this.addEventListener("onscrollend" in this ? "scrollend" : "scroll", this.scrolled, { passive: true });
        window.addEventListener("keydown", this.keyed);
        requestAnimationFrame(() => this.go(this.page, "instant"));
      }
      connectedMoveCallback() {}
      disconnectedCallback() {
        this.removeEventListener("onscrollend" in this ? "scrollend" : "scroll", this.scrolled);
        window.removeEventListener("keydown", this.keyed);
        this.resized.disconnect();
        clearTimeout(this.settling);
        this.listening = false;
      }
      count() {
        return this.children.length;
      }
      shown() {
        const pages = Array.from(this.children);
        return pages.reduce((nearest, page, index) =>
          Math.abs(page.offsetLeft - this.scrollLeft) < Math.abs(pages[nearest].offsetLeft - this.scrollLeft) ? index : nearest, 0);
      }
      go(index, behavior) {
        const page = this.children[index];
        if (page) clearTimeout(this.settling), this.scrollTo({ left: page.offsetLeft, behavior });
      }
      settle() {
        const at = this.shown();
        const page = this.children[at];
        if (page && Math.abs(this.scrollLeft - page.offsetLeft) > 1) this.go(at, "instant");
        if (at === this.page) return;
        this.current = at;
        this.dispatchEvent(new CustomEvent("pages-turned", { detail: { page: at }, bubbles: true }));
      }
      key(event) {
        if (event.defaultPrevented || event.altKey || event.metaKey || event.ctrlKey || event.shiftKey) return;
        const target = event.target instanceof Element ? event.target : null;
        if (target?.closest("input, textarea, select, [contenteditable], x-slot, .wb-surface, [role=dialog], [role=menu]")) return;
        if (target && target !== document.body && !target.closest(".wb-home")) return;
        const next = TeaideHost.turn(event.key, this.page, this.count());
        if (next === this.page) return;
        event.preventDefault();
        this.current = next;
        this.go(next, reduced.matches ? "instant" : "smooth");
        this.dispatchEvent(new CustomEvent("pages-turned", { detail: { page: next }, bubbles: true }));
      }
    }
  );

  let press = null;
  const release = () => {
    if (press) clearTimeout(press.timer);
    press = null;
  };
  document.addEventListener(
    "pointerdown",
    (event) => {
      const held = event.target instanceof Element ? event.target.closest(".wb-home [data-widget], .wb-home [data-hold]") : null;
      release();
      if (!held || event.button > 0 || !event.isPrimary) return;
      const target = event.pointerType === "touch" && held.hasAttribute("data-hold") ? "indicator" : "widget";
      const gesture = TeaideHost.gesture(target, event.clientX, event.clientY, () => held.dispatchEvent(new CustomEvent("hold")));
      press = { held, pointer: event.pointerId, gesture, timer: setTimeout(gesture.hold, TeaideHost.holdDelay) };
    },
    true
  );
  document.addEventListener(
    "pointermove",
    (event) => {
      if (press?.pointer === event.pointerId) press.gesture.move(event.clientX, event.clientY);
    },
    true
  );
  document.addEventListener(
    "click",
    (event) => {
      if (!press || press.gesture.finish() === "tap") return;
      if (press.held.contains(event.target) ||
          (press.held.hasAttribute("data-hold") && event.target instanceof Element && event.target.closest(".wb-home [data-hold]"))) {
        event.preventDefault();
        event.stopImmediatePropagation();
      }
      release();
    },
    true
  );
  document.addEventListener(
    "pointerup",
    () => {
      if (!press) return;
      clearTimeout(press.timer);
      if (press.gesture.finish() === "tap") release();
    },
    true
  );
  document.addEventListener("pointercancel", release, true);
  document.addEventListener("contextmenu", (event) => {
    if (event.target instanceof Element && event.target.closest(".wb-home [data-widget], .wb-home [data-hold]")) event.preventDefault();
  });

  const viewport = window.visualViewport;
  if (viewport) {
    const covered = () => {
      const home = document.querySelector(".wb-home");
      if (!home) return;
      const hidden = Math.max(0, window.innerHeight - viewport.height - viewport.offsetTop);
      home.style.setProperty("--hs-kb", `${Math.round(hidden)}px`);
    };
    viewport.addEventListener("resize", covered);
    viewport.addEventListener("scroll", covered);
  }
})();
