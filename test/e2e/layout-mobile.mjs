// The Mobile arrangement's states for layout.mjs (TEAIDE_LAYOUT_MOBILE=1): every page of the arrangement, empty and
// with the replay goal's question, consent card, diff, one file of the change, a comment, the file portal and an Ask
// thread, all examined with layout.mjs's checks plus touch targets of at least 44 px.
export const walk = async ({ page, examine, settled, frames, demo }) => {
  const go = async (path) => {
    await page.evaluate((path) => (location.hash = path), path);
    await settled((path) => document.querySelector("#mobile-place")?.dataset.screen === path, path, 5000);
    await frames();
  };
  const quiet = () => page.evaluate(() => document.querySelectorAll("#notices cds-toast-notification").forEach((toast) => (toast.open = false)));
  const closeOverlays = async () => {
    for (let i = 0; i < 3 && (await page.evaluate(() => !!document.querySelector("cds-modal[open]"))); i++) {
      await page.keyboard.press("Escape");
      await frames();
    }
  };

  await go("#/inbox");
  await examine("mobile-inbox-empty");
  await page.locator("cds-header-menu-button").first().click();
  await frames();
  await examine("mobile-nav");
  await page.locator("cds-header-menu-button").first().click();
  await frames();
  for (const [path, name] of [
    ["#/goals", "mobile-goals-empty"],
    ["#/threads", "mobile-threads-empty"],
    ["#/notifications", "mobile-notifications"],
    ["#/device", "mobile-device"],
    ["#/new", "mobile-compose"],
  ])
    await go(path).then(() => examine(name));
  await go("#/new/context");
  await page.locator("#mobile-context-search input").fill("route");
  if (await settled(() => document.querySelectorAll("#mobile-context-results .mobile-row").length > 0, null, 10000)) await examine("mobile-context-picker");

  await go("#/widgets");
  await settled((cards) => document.querySelectorAll("#mobile-place .hosted").length >= cards, demo.cards, 60000);
  for (let step = 0; step < 80; step++) {
    const done = await page.evaluate(() => {
      const place = document.querySelector("#mobile-place");
      place.scrollTop += place.clientHeight;
      return place.scrollTop + place.clientHeight >= place.scrollHeight - 1;
    });
    await frames();
    if (done) break;
  }
  await settled(() => document.querySelectorAll("#mobile-place x-lazy").length === 0, null, 20000);
  await page.evaluate(() => (document.querySelector("#mobile-place").scrollTop = 0));
  await examine("mobile-widgets");
  const pages = await page.evaluate(() => [...document.querySelectorAll("#mobile-nav cds-side-nav-link")].map((link) => link.getAttribute("href")).filter((href) => href?.startsWith("#/screen/")));
  for (const path of pages) {
    await go(path);
    await settled(() => document.querySelectorAll("#mobile-place .cds--skeleton__text").length === 0, null, 10000);
    await examine(`mobile-screen-${path.slice("#/screen/".length).toLowerCase()}`);
  }

  await go("#/new");
  await page.locator('[data-name="mobile-draft"] textarea').fill(demo.goal);
  await page.locator("#mobile-submit").click();
  await settled(() => document.querySelectorAll("#mobile-goals .mobile-agent").length >= 2, null, 60000);
  await examine("mobile-goals");
  await go("#/inbox");
  const seen = new Set();
  for (let round = 0; round < 30 && seen.size < 4; round++) {
    if (!(await settled(() => document.querySelectorAll("#mobile-inbox-list .mobile-row").length > 0, null, demo.wait))) break;
    if (!seen.has("inbox")) {
      seen.add("inbox");
      await examine("mobile-inbox");
    }
    const key = await page.evaluate(
      (seen) => [...document.querySelectorAll("#mobile-inbox-list .mobile-row")].map((row) => row.dataset.key).find((key) => !seen.includes(key.split(":")[0])) ?? document.querySelector("#mobile-inbox-list .mobile-row")?.dataset.key,
      [...seen],
    );
    const kind = key.split(":")[0];
    await quiet();
    await go(`#/item/${key}`);
    if (!seen.has(kind)) {
      seen.add(kind);
      await settled(() => !document.querySelector("#mobile-place .cds--skeleton__text"), null, 5000);
      await examine(`mobile-${kind}`);
    }
    if (kind === "decision") await page.locator("#mobile-choices cds-button").first().click();
    else if (kind === "consent") await page.locator("#mobile-allow").click();
    else if (kind === "conflict") await page.locator("#mobile-theirs").click();
    else if (kind === "diff") {
      if (!seen.has("change")) {
        seen.add("change");
        await page.locator("#mobile-files .mobile-row").first().click();
        await settled(() => document.querySelectorAll(".mobile-patch .w-patch-line").length > 0, null, 5000);
        await examine("mobile-change");
        await page.locator(".mobile-patch .w-patch-added .w-patch-comment").first().click();
        if (await settled(() => !!document.querySelector('[data-name="mobile-comment-text"]'), null, 5000)) await examine("mobile-comment");
        await page.locator("#mobile-open-file").click();
        if (await settled(() => document.querySelector("#portal x-editor .cm-content")?.textContent.length > 0, null, 10000)) await examine("mobile-portal");
        await closeOverlays();
        await go(`#/item/${key}`);
      }
      await page.locator("#mobile-accept").click();
    }
    await settled((key) => !document.querySelector(`#mobile-inbox-list .mobile-row[data-key="${key}"]`) && document.querySelector("#mobile-place")?.dataset.screen === "#/inbox", key, 15000);
    await frames();
  }

  await go("#/new");
  await page.locator('#mobile-mode cds-content-switcher-item[value="ask"]').click();
  await page.locator('[data-name="mobile-draft"] textarea').fill("Why does GET /api/posts fail after the migration?");
  await page.locator("#mobile-submit").click();
  if (await settled(() => document.querySelectorAll("#ask .ask-sources cds-link").length > 0, null, 30000)) await examine("mobile-thread");
  await closeOverlays();
  await go("#/threads");
  await examine("mobile-threads");
};
