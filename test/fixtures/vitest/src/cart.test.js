import { describe, expect, it } from "vitest";
import { summary, total } from "./cart.js";

const lines = [
  { price: 3, quantity: 2 },
  { price: 10, quantity: 1 },
];

describe("cart", () => {
  it("adds up the lines", () => {
    expect(total(lines)).toBe(16);
  });

  it("is empty without lines", () => {
    expect(total([])).toBe(0);
  });

  it("summarises the order", () => {
    expect(summary(lines)).toEqual({ items: 3, total: 16, currency: "USD" });
  });
});
