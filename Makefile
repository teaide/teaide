# The releases (docs/release.md): TeaIDE.app and its disk image for macOS on Apple silicon, and the Linux tarballs and
# .debs. `make setup` once, then `make build`, `make test` and `make run` (docs/dev.md): the OCaml switch, its packages,
# Dartea and the npm packages, each at the version this repository names.
.PHONY: setup build test run app app-debug app-smoke linux linux-smoke

export TEAIDE_OPAM_SWITCH := $(or $(TEAIDE_OPAM_SWITCH),$(OPAMSWITCH),teaide)
export DARTEA ?= $(CURDIR)/_dartea/_build/default/bin/main.exe
export IBM_TELEMETRY_DISABLED := true
in_switch = opam exec --switch=$(TEAIDE_OPAM_SWITCH) --

setup:
	git submodule update --init --recursive vendor/teagent
	sh packaging/build-machine.sh
	$(in_switch) scripts/build-dartea.sh _dartea
	$(in_switch) dune build --root . @elements/elements
	cd shell && npm ci && $(in_switch) npm run kit

build:
	$(in_switch) dune build --root . @default

test:
	$(in_switch) dune build --root . @default @runtest

# make run PROJECT=~/some/project
run:
	$(in_switch) dune exec --root . teaide -- $(PROJECT)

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
