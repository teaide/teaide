export const total = (lines) => lines.reduce((sum, line) => sum + line.price * line.quantity, 0);

export const summary = (lines) => ({
  items: lines.reduce((count, line) => count + line.quantity, 0),
  total: total(lines),
  currency: "EUR",
});

export const slug = (title) =>
  title
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-|-$/g, "");
