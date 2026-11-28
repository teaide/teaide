((points) => {
  const where = (element) => {
    const parts = [];
    for (let node = element; node && node.nodeType === 1 && parts.length < 3; node = node.parentElement) {
      let part = node.localName;
      if (node.id) {
        parts.unshift(`${part}#${node.id}`);
        break;
      }
      const named = [...node.classList].find((name) => !/^(cds--|is-|has-)/.test(name)) ?? node.classList[0];
      if (named) part += `.${named}`;
      parts.unshift(part);
    }
    return parts.join(" > ");
  };
  return points.map((point) => {
    const element = document.elementFromPoint(point.x, point.y);
    if (element === null || element === document.documentElement || element === document.body) return null;
    const box = element.getBoundingClientRect();
    const chain = [];
    for (let node = element; node && node.nodeType === 1 && node !== document.body && chain.length < 6; node = node.parentElement) chain.push(where(node));
    return {
      where: where(element),
      chain,
      text: (element.innerText || element.textContent || "").replace(/\s+/g, " ").trim().slice(0, 80),
      box: { x: box.x + scrollX, y: box.y + scrollY, width: box.width, height: box.height },
    };
  });
})
