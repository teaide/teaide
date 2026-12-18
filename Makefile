# The releases (docs/release.md): TeaIDE.app and its disk image for macOS on Apple silicon, and the Linux tarballs and
# .debs. Everything else builds with dune.
.PHONY: app app-debug app-smoke linux linux-smoke

app:
	scripts/package-mac.sh
	dune build scripts/install.sh && cp -f _build/default/scripts/install.sh dist/install.sh

app-debug:
	scripts/package-mac.sh --debug --no-dmg

app-smoke:
	node test/e2e/app.mjs

# On Linux: this machine's processor. On a Mac: both processors in OrbStack machines.
linux:
	if [ "$$(uname -s)" = Linux ]; then scripts/package-linux.sh; else scripts/package-linux-orb.sh; fi
	dune build scripts/install.sh && cp -f _build/default/scripts/install.sh dist/install.sh

linux-smoke:
	dune build scripts/install.sh
	node test/e2e/linux.mjs
