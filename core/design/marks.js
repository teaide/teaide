((asked) => {
  const visible = (element) => {
    const box = element.getBoundingClientRect();
    const style = getComputedStyle(element);
    return box.width > 0 && box.height > 0 && style.visibility !== "hidden" && style.display !== "none";
  };
  const found = (selector) => {
    try {
      return [...document.querySelectorAll(selector)].filter(visible).slice(0, 6);
    } catch (error) {
      return [];
    }
  };
  const page = (box) => ({ x: box.x + scrollX, y: box.y + scrollY, width: box.width, height: box.height });
  const whole = { x: 0, y: 0, width: document.documentElement.scrollWidth, height: document.documentElement.scrollHeight };
  const focused =
    asked.focus.selector !== undefined
      ? (() => {
          const element = found(asked.focus.selector)[0];
          return element === undefined ? null : page(element.getBoundingClientRect());
        })()
      : asked.focus.region;
  if (focused === null) return { area: null, marks: [] };
  const margin = 16;
  const left = Math.max(0, focused.x - margin);
  const top = Math.max(0, focused.y - margin);
  const area = {
    x: left,
    y: top,
    width: Math.max(1, Math.min(whole.width, focused.x + focused.width + margin) - left),
    height: Math.max(1, Math.min(whole.height, focused.y + focused.height + margin) - top),
  };
  const meets = (box) => box.x < area.x + area.width && box.x + box.width > area.x && box.y < area.y + area.height && box.y + box.height > area.y;
  const layer = document.createElement("div");
  layer.setAttribute("aria-hidden", "true");
  layer.style.cssText = "position:absolute;left:0;top:0;width:0;height:0;z-index:2147483647;pointer-events:none";
  document.body.appendChild(layer);
  const marks = asked.marks.map((mark) => {
    const boxes = mark.selectors.flatMap(found).map((element) => page(element.getBoundingClientRect())).filter(meets);
    boxes.forEach((box, index) => {
      const outline = document.createElement("div");
      outline.style.cssText = `position:absolute;left:${box.x}px;top:${box.y}px;width:${box.width}px;height:${box.height}px;outline:2px solid #ff00ff;outline-offset:-1px`;
      layer.appendChild(outline);
      if (index === 0) {
        const label = document.createElement("div");
        label.textContent = String(mark.number);
        label.style.cssText = `position:absolute;left:${Math.max(area.x, box.x)}px;top:${Math.max(area.y, box.y)}px;min-width:14px;height:14px;padding:0 3px;background:#ff00ff;color:#ffffff;font:600 11px/14px sans-serif;text-align:center`;
        layer.appendChild(label);
      }
    });
    return { number: mark.number, boxes };
  });
  return { area, marks };
})
