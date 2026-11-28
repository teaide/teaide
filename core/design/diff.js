(async () => {
  const load = (source) =>
    new Promise((loaded, failed) => {
      const image = new Image();
      image.onload = () => loaded(image);
      image.onerror = () => failed(new Error("could not load " + source));
      image.src = source;
    });
  const [before, after] = await Promise.all([load("before.png"), load("after.png")]);
  const width = Math.max(before.naturalWidth, after.naturalWidth);
  const height = Math.max(before.naturalHeight, after.naturalHeight);
  const drawn = (image) => {
    const canvas = document.createElement("canvas");
    canvas.width = width;
    canvas.height = height;
    const context = canvas.getContext("2d");
    context.drawImage(image, 0, 0);
    return { canvas, data: context.getImageData(0, 0, width, height) };
  };
  const a = drawn(before);
  const b = drawn(after);
  const output = new ImageData(width, height);
  const changed = pixelmatch(a.data.data, b.data.data, output.data, width, height, { threshold: 0.1 });
  const cell = 16;
  const columns = Math.ceil(width / cell);
  const rows = Math.ceil(height / cell);
  const hot = new Uint8Array(columns * rows);
  for (let y = 0; y < height; y++)
    for (let x = 0; x < width; x++) {
      const at = (y * width + x) * 4;
      if (output.data[at] === 255 && output.data[at + 1] === 0 && output.data[at + 2] === 0) hot[Math.floor(y / cell) * columns + Math.floor(x / cell)] = 1;
    }
  const seen = new Uint8Array(columns * rows);
  const regions = [];
  for (let start = 0; start < hot.length; start++) {
    if (!hot[start] || seen[start]) continue;
    const stack = [start];
    seen[start] = 1;
    let left = columns, top = rows, right = 0, bottom = 0;
    while (stack.length > 0) {
      const at = stack.pop();
      const x = at % columns;
      const y = Math.floor(at / columns);
      left = Math.min(left, x);
      top = Math.min(top, y);
      right = Math.max(right, x);
      bottom = Math.max(bottom, y);
      for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
        const nx = x + dx;
        const ny = y + dy;
        const next = ny * columns + nx;
        if (nx >= 0 && ny >= 0 && nx < columns && ny < rows && hot[next] && !seen[next]) {
          seen[next] = 1;
          stack.push(next);
        }
      }
    }
    const x = left * cell;
    const y = top * cell;
    regions.push({ x, y, width: Math.min(width, (right + 1) * cell) - x, height: Math.min(height, (bottom + 1) * cell) - y });
  }
  regions.sort((p, q) => q.width * q.height - p.width * p.height);
  const shown = regions.slice(0, 4);
  const png = (canvas) => canvas.toDataURL("image/png").split(",")[1];
  const marked = document.createElement("canvas");
  marked.width = width;
  marked.height = height;
  const context = marked.getContext("2d");
  context.putImageData(output, 0, 0);
  context.lineWidth = 2;
  context.strokeStyle = "#ff00ff";
  shown.forEach((region) => context.strokeRect(region.x + 1, region.y + 1, region.width - 2, region.height - 2));
  const crops = shown.map((region) => {
    const margin = 16;
    const x = Math.max(0, region.x - margin);
    const y = Math.max(0, region.y - margin);
    const w = Math.min(width, region.x + region.width + margin) - x;
    const h = Math.min(height, region.y + region.height + margin) - y;
    const scale = Math.min(1, 1000 / Math.max(w * 2, h));
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(w * 2 * scale));
    canvas.height = Math.max(1, Math.round(h * scale));
    const crop = canvas.getContext("2d");
    crop.drawImage(a.canvas, x, y, w, h, 0, 0, canvas.width / 2, canvas.height);
    crop.drawImage(b.canvas, x, y, w, h, canvas.width / 2, 0, canvas.width / 2, canvas.height);
    return { x, y, width: w, height: h, png: png(canvas) };
  });
  return {
    width,
    height,
    resized: before.naturalWidth !== after.naturalWidth || before.naturalHeight !== after.naturalHeight,
    changed,
    total: width * height,
    regions,
    png: png(marked),
    crops,
  };
})()
