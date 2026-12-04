# The IDE Store, 2026-12-05

These shots come from `test/e2e/store.mjs` on a copy of `examples/store`. The 1440 × 900 shots are the Classic IDE
with the Store as a document. The 390 × 844 shots are the phone's IDE Store screen, in g10.

- `browse-*`: the apps, the kind tags and the search.
- `page-*`: Snake's page, with its screenshot, seal, rights, versions and facts.
- `consent-*`: the install card, with the seal and the rights.
- `running-*`: Snake running after the install.
- `installed-*`: installed apps, with Snake's update to 1.1.0 waiting.
- `remove-*`: Remove, asking whether to keep or delete the app's data.

The geometry probe (`geometry-probe.mjs`) finds nothing on the apps list or on Snake's page at 320, 390, 768, 1024
or 1440: no text off the inset, no second left edge, no broken word, nothing cut and no sideways scroll.

The Store follows `docs/design/DESIGN.md`:
- Carbon tokens only.
- Rows run edge to edge with their text on the inset.
- One primary button per view.
- The seal is an icon and a word. The icon is coloured only to repeat what the word says.
- Kinds are Carbon's selectable tags.
- Browse and Installed use a low-contrast content switcher.
- Remove's question is a callout with a warning edge, not a modal.
