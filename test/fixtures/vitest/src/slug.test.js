import { expect, test } from "vitest";
import { slug } from "./cart.js";

test("lowercases and joins words", () => {
  expect(slug("Hello World")).toBe("hello-world");
});

test("drops punctuation at the ends", () => {
  expect(slug("  Hi, there!  ")).toBe("hi-there");
});

test.skip("keeps unicode letters", () => {
  expect(slug("Crème brûlée")).toBe("crème-brûlée");
});
