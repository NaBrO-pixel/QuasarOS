# QuasarOS desktop components (README.md). Run from this directory or with
# `make -C desktop`.
#
# Needs: GNU make, NovaC's `ncc` and glibc. Everything is written under
# $(OUT).
#
#   make            build $(OUT)/quasar-app-entries
#   make test QUASAR=path/to/quasar
#                   unit tests and tests/run.sh (QUASAR defaults to the
#                   emulator's build, ../quasar/emulator/build/out/quasar)
#   make install    install under $(DESTDIR)$(PREFIX): the program, its
#                   manual page and the systemd user units
#   make clean

NCC ?= ncc
OUT ?= build/out
NCFLAGS ?= -O2
PREFIX ?= /usr/local
BINDIR ?= $(PREFIX)/bin
MANDIR ?= $(PREFIX)/share/man
# systemd reads user units from /usr/lib/systemd/user and, for local
# installs, /usr/local/lib/systemd/user (systemd.unit(5)).
USERUNITDIR ?= $(PREFIX)/lib/systemd/user
# The directory holding the quasar program the units run.
QUASAR_BINDIR ?= $(BINDIR)
# The package applications directory Quasar searches for that program
# (quasar/emulator/docs/APPLICATIONS.md): <install>/lib/quasar/Applications.
QUASAR_PKGAPPS ?= $(abspath $(QUASAR_BINDIR)/..)/lib/quasar/Applications

HERE := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
# NovaC module root: modules are named desktop.<dir>.<file>.
ROOT := $(abspath $(HERE)/..)
NC := $(NCC) -Werror $(NCFLAGS) --module-path $(ROOT)
QUASAR ?= $(ROOT)/quasar/emulator/build/out/quasar
SUBST = sed -e 's|@BINDIR@|$(BINDIR)|g' -e 's|@QUASAR_BINDIR@|$(QUASAR_BINDIR)|g' -e 's|@QUASAR_PKGAPPS@|$(QUASAR_PKGAPPS)|g'

ENTRIES := $(wildcard $(HERE)/entries/*.nc)

.PHONY: all test install clean check-ncc

all: $(OUT)/quasar-app-entries

check-ncc:
	@command -v $(NCC) >/dev/null 2>&1 || { echo "error: '$(NCC)' not found; build NovaC and set NCC=/path/to/ncc" >&2; exit 1; }

$(OUT)/quasar-app-entries: $(ENTRIES) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $(HERE)/entries/main.nc -o $@

$(OUT)/test_entry: $(HERE)/tests/test_entry.nc $(ENTRIES) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $< -o $@

test: $(OUT)/quasar-app-entries $(OUT)/test_entry
	$(OUT)/test_entry
	@test -x "$(QUASAR)" || { echo "error: no quasar at $(QUASAR); build the emulator or set QUASAR" >&2; exit 2; }
	sh $(HERE)/tests/run.sh $(OUT)/quasar-app-entries $(abspath $(QUASAR)) $(abspath $(OUT))/entries-test
	sh $(HERE)/tests/units.sh $(HERE)/systemd $(OUT)/quasar-app-entries $(abspath $(QUASAR))

install: $(OUT)/quasar-app-entries
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(MANDIR)/man1 $(DESTDIR)$(USERUNITDIR)
	install -m 0755 $(OUT)/quasar-app-entries $(DESTDIR)$(BINDIR)/quasar-app-entries
	install -m 0644 $(HERE)/man/quasar-app-entries.1 $(DESTDIR)$(MANDIR)/man1/quasar-app-entries.1
	for u in quasar-app-entries.service quasar-app-entries.path; do \
	    $(SUBST) $(HERE)/systemd/$$u.in > $(DESTDIR)$(USERUNITDIR)/$$u && chmod 0644 $(DESTDIR)$(USERUNITDIR)/$$u || exit 1; \
	done

clean:
	rm -rf $(OUT)
