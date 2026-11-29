# TeaIDE.app and its disk image for macOS on Apple silicon (docs/release.md). Everything else builds with dune.
.PHONY: app app-debug app-smoke

app:
	scripts/package-mac.sh

app-debug:
	scripts/package-mac.sh --debug --no-dmg

app-smoke:
	node test/e2e/app.mjs
