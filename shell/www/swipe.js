// A swipe on a widget's key area (Widget.keys, the shell's .w-keys) is the arrow key in its direction: a touch that
// moves at least 24 CSS pixels, mostly along one axis, sends that area a keydown for ArrowLeft, ArrowRight, ArrowUp or
// ArrowDown, so a game played with the arrows plays on a phone. The area keeps the page from scrolling under the finger.
(() => {
  const least = 24;
  const started = new WeakMap();
  const area = (event) => (event.target instanceof Element ? event.target.closest(".w-keys") : null);
  document.addEventListener(
    "touchstart",
    (event) => {
      const keys = area(event);
      if (keys && event.touches.length === 1) started.set(keys, { x: event.touches[0].clientX, y: event.touches[0].clientY });
    },
    { passive: true },
  );
  document.addEventListener(
    "touchmove",
    (event) => {
      const keys = area(event);
      if (keys && started.has(keys) && event.cancelable) event.preventDefault();
    },
    { passive: false },
  );
  document.addEventListener("touchend", (event) => {
    const keys = area(event);
    const from = keys && started.get(keys);
    if (!from) return;
    started.delete(keys);
    const dx = event.changedTouches[0].clientX - from.x;
    const dy = event.changedTouches[0].clientY - from.y;
    if (Math.max(Math.abs(dx), Math.abs(dy)) < least) return;
    const key = Math.abs(dx) > Math.abs(dy) ? (dx > 0 ? "ArrowRight" : "ArrowLeft") : dy > 0 ? "ArrowDown" : "ArrowUp";
    keys.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }));
  });
})();
