// The chrome a suite drives: the built-in screens (side navigation, the Code screen, the header's command line) or a
// workspace pack (the Classic IDE pack's rail, documents, agent pane and status bar; the Tiled pack's tiles and status
// line; the Live tiles pack's start screen). TEAIDE_WORKSPACE=builtin, classic-ide, tiled or tiles asks for one; unset, a
// suite drives the Classic IDE. The shell's own default is the home screen (packs/home), so the address always names the
// chrome. Every journey goes through what a person would use in that chrome.

const suitesDefault = "classic-ide";
const asked = process.env.TEAIDE_WORKSPACE ?? "";
export const workspace = asked === "" ? suitesDefault : asked;
export const packed = workspace !== "builtin";
// The Tiled pack (packs/tiled) has no rail and no header: its tiles and its status line are its whole chrome.
export const tiled = workspace === "tiled";
// The Live tiles pack (packs/tiles) is a start screen of live tiles; each opens its thing full screen under a thin bar.
export const tiles = workspace === "tiles";
export const mode = `${workspace}${asked === "" ? " (the suites' default)" : ""}`;

// The Classic IDE opens a project on Agents until the person picks a layout; a suite that drives the IDE asks for the
// Code layout in the address, as a person would pick it once from the Layout menu, unless it asks for none (the
// workspace's own first layout).
export const address = (url, { layout = "Code" } = {}) => {
  const parsed = new URL(url);
  parsed.searchParams.set("workspace", workspace);
  if (workspace === "classic-ide" && layout !== "") parsed.searchParams.set("layout", layout);
  return parsed.toString();
};

// The address of the Classic IDE pack, for the suites that drive it without the chrome helpers (the shell's default is the
// home screen).
export const classicIde = (url) => {
  const parsed = new URL(url);
  parsed.searchParams.set("workspace", "classic-ide");
  return parsed.toString();
};

// The address of the built-in screens, for the suites that drive only them (they have no pack mode yet).
export const builtinOnly = (url) => {
  const parsed = new URL(url);
  parsed.searchParams.set("workspace", "builtin");
  return parsed.toString();
};

const exactly =(text) => new RegExp(`^\\s*${text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\s*$`);

// The chrome a page drew, once it drew one: the pack's rail or canvas, or the built-in side navigation. A suite that
// asked for one and got the other stops here instead of failing every later check.
export const drawn = async (page, timeout = 120000) => {
  await page.waitForSelector("main.ui-ide, .wb-canvas, .wb-tiles, .st-groups, cds-side-nav", { state: "attached", timeout });
  const got = await page.evaluate(() => (document.querySelector("main.ui-ide, .wb-canvas, .wb-tiles, .st-groups") ? "pack" : "builtin"));
  if ((got === "pack") !== packed) throw new Error(`asked for the ${mode} workspace, the shell drew the ${got} chrome`);
};

// A command run from the palette: the pack's command centre, else Space's finder.
export const command = async (page, name, { timeout = 10000 } = {}) => {
  for (let tries = 0; tries < 3 && !(await page.locator("#finder").count()); tries++) {
    if (tries > 0) {
      console.log(`chrome.command: the palette did not open for "${name}"; ${await page.evaluate(() => `focus on ${document.activeElement?.outerHTML.slice(0, 120)}, overlays ${[...document.querySelectorAll("cds-modal[open], #queue, #portal, #ask")].map((e) => e.id || e.localName).join(",")}`)}`);
      await page.screenshot({ path: `${process.env.TMPDIR ?? "/tmp"}/teaide-palette-missed.png` }).catch(() => null);
      await page.keyboard.press("Escape");
    }
    if (packed) await page.locator("#command-centre").click();
    else await page.keyboard.press("Meta+Shift+P");
    await page.waitForSelector("#finder", { timeout: timeout / 2 }).catch(() => null);
  }
  await page.locator("#file-search input").fill(`>${name}`);
  const option = page.locator("#finder [role=option]").filter({ has: page.locator(".palette-name", { hasText: exactly(name) }) }).first();
  await option.waitFor({ timeout });
  await option.click();
  await page.waitForSelector("#finder", { state: "detached", timeout });
};

// A place of the shell by the name the built-in side navigation gives it: Agents, Widgets, Code, Projects or a
// screen's title. In a pack the board, the gallery, the projects and screens open as documents of the editor area,
// and Code is the editor area itself.
export const go = async (page, place, { timeout = 30000 } = {}) => {
  if (!packed) {
    await page.locator("cds-side-nav-link", { hasText: exactly(place) }).first().click({ timeout });
    return;
  }
  if (place === "Code") return;
  await command(page, `Show ${place}`, { timeout });
};

// Whether the shell offers a screen by that title: a side navigation link, or the pack palette's "Show <title>".
export const offers = async (page, title) => {
  if (!packed) return (await page.locator("cds-side-nav-link", { hasText: exactly(title) }).count()) > 0;
  const opened = (await page.locator("#finder").count()) > 0;
  if (!opened) {
    await page.locator("#command-centre").click();
    await page.waitForSelector("#finder", { timeout: 5000 });
  }
  await page.locator("#file-search input").fill(`>Show ${title}`);
  const found = await page
    .locator("#finder [role=option]")
    .filter({ has: page.locator(".palette-name", { hasText: exactly(`Show ${title}`) }) })
    .first()
    .waitFor({ timeout: 1000 })
    .then(() => true, () => false);
  if (!opened) {
    await page.keyboard.press("Escape");
    await page.waitForSelector("#finder", { state: "detached", timeout: 5000 }).catch(() => null);
  }
  return found;
};

// The titles of every screen the shell offers: the side navigation's links past its places, or the palette's
// "Show <screen>" commands.
export const screens = async (page) => {
  if (!packed)
    return page.evaluate(() => [...document.querySelectorAll("cds-side-nav-link")].map((link) => link.textContent.trim()).filter((name) => !["Agents", "Widgets", "Code", "Projects", "IDE Store"].includes(name)));
  await page.locator("#command-centre").click();
  await page.waitForSelector("#finder", { timeout: 5000 });
  await page.locator("#file-search input").fill(">Show");
  await page.locator('#finder [data-command^="screen:"]').first().waitFor({ timeout: 5000 }).catch(() => null);
  const titles = await page.evaluate(() => [...document.querySelectorAll('#finder [data-command^="screen:"] .palette-name')].map((name) => name.textContent.trim().replace(/^Show /, "")));
  await page.keyboard.press("Escape");
  await page.waitForSelector("#finder", { state: "detached", timeout: 5000 }).catch(() => null);
  return titles;
};

// Where a new goal or a question is typed: the header's command line, or the pack's agent pane composer (shown first),
// on a new chat: with a chat shown, the composer replies in it (docs/dogfood D28), so its New chat is pressed first.
export const composer = async (page) => {
  if (packed) {
    if (!(await page.locator("#pack-composer").isVisible().catch(() => false)))
      await page.locator(tiles ? '.st-tile[data-tile="view:agent"]' : '[data-status="running"]').click();
    await page.locator("#pack-composer").waitFor({ state: "visible", timeout: 30000 });
    const fresh = page.locator(".wb-composer-new").first();
    if (await fresh.isVisible().catch(() => false)) {
      await fresh.click();
      await page.waitForFunction(() => /new chat/i.test(document.querySelector("#pack-composer")?.getAttribute("placeholder") ?? ""), null, { timeout: 5000 }).catch(() => null);
    }
    return page.locator("#pack-composer");
  }
  return page.locator("#command-line input");
};

export const composerSelector = packed ? "#pack-composer" : "#command-line input";

// What the shell said: its toasts' subtitles on the built-in screens; in a pack the status bar's message beside the
// bell, else an error toast.
export const said = (page) =>
  page.evaluate(
    (packed) =>
      packed
        ? ([document.querySelector(".wb-status .wb-status-message, .wb-canvas-said .wb-status-message, .st-startbar .st-said[role=status], .st-appbar .st-said[role=status]")].map((said) => said && document.getElementById(said.getAttribute("aria-describedby"))?.textContent)[0] ?? document.querySelector("#notices cds-toast-notification")?.getAttribute("subtitle") ?? "")
        : [...document.querySelectorAll("#notices cds-toast-notification")].map((toast) => toast.getAttribute("subtitle") ?? "").join(" | "),
    packed,
  );

// The title of the screen in front: its page header's title on the built-in screens; in a pack, the label of the
// focused editor group's active tab (a screen opens as a document whose tab names it).
export const screenTitle = (page) =>
  page.evaluate((packed) => {
    if (!packed) return document.querySelector("#screen .cds--page-header__content__title")?.innerText ?? "";
    const tabs = document.querySelector(".code-group-focused #code-tabs, .code-group-focused cds-tabs") ?? document.querySelector("#code-tabs");
    const active = tabs?.getAttribute("value");
    return ([...(tabs?.querySelectorAll("cds-tab") ?? [])].find((tab) => tab.getAttribute("value") === active)?.innerText ?? "").trim();
  }, packed);

// Resolves once a condition the suite reads through the page holds, rejects after the timeout (like waitForFunction).
export const until = async (page, condition, timeout = 5000) => {
  const ends = Date.now() + timeout;
  while (Date.now() < ends) {
    if (await condition()) return true;
    await page.waitForTimeout(100);
  }
  throw new Error(`not within ${timeout} ms`);
};

// The tokens spent, the core connection and what waits, in the header (built-in) or the status bar (pack).
export const tokens = (page) =>
  packed
    ? page.evaluate(() => document.getElementById(document.querySelector('[data-status="tokens"]')?.getAttribute("aria-describedby"))?.textContent ?? null)
    : page.getAttribute("#tokens", "aria-label");
export const connection = packed ? '[data-status="core"]' : "#connection";
// What the connection item says: its Carbon tooltip in a pack, its label in the header.
export const connectionSays = (page) =>
  page.evaluate(
    ({ selector, packed }) => {
      const item = document.querySelector(selector);
      return (packed ? document.getElementById(item?.getAttribute("aria-describedby") ?? "")?.textContent : item?.getAttribute("aria-label")) ?? "";
    },
    { selector: connection, packed },
  );
export const queue = "#queue-action";

// Shows a pack's dock view through its rail item, unless it is drawn already (picking the current item folds the dock).
export const showView = async (page, view, { timeout = 10000 } = {}) => {
  if (!(await page.locator(`.wb-view[data-view="${view}"]`).count())) await page.locator(`#rail cds-side-nav-link[data-view="${view}"]`).click();
  await page.waitForSelector(`.wb-view[data-view="${view}"]`, { timeout });
};
