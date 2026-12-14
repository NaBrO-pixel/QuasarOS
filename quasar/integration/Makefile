# QuasarOS integration files for Quasar (README.md). Run from this
# directory or with `make -C quasar/integration`.
#
#   make install   install under $(DESTDIR)$(PREFIX): the quasar-exec
#                  interpreter and the binfmt_misc registration for
#                  systemd-binfmt and for binfmt-support
#   make test QUASAR=path/to/quasar SDK=path/to/sdk
#                  the checks in tests/run.sh
#
# The paths inside the installed files are derived from PREFIX, so the
# files are generated at install time from their .in templates.

PREFIX ?= /usr/local
BINDIR ?= $(PREFIX)/bin
LIBEXECDIR ?= $(PREFIX)/libexec
DATADIR ?= $(PREFIX)/share
# systemd reads /usr/lib/binfmt.d whatever the prefix (binfmt.d(5)).
BINFMTDIR ?= $(PREFIX)/lib/binfmt.d
HERE := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
SUBST = sed -e 's|@BINDIR@|$(BINDIR)|g' -e 's|@LIBEXECDIR@|$(LIBEXECDIR)|g' -e 's|@DATADIR@|$(DATADIR)|g'

.PHONY: install test

install:
	install -d $(DESTDIR)$(LIBEXECDIR)/quasar $(DESTDIR)$(BINFMTDIR) $(DESTDIR)$(DATADIR)/binfmts
	$(SUBST) $(HERE)/bin/quasar-exec.in > $(DESTDIR)$(LIBEXECDIR)/quasar/quasar-exec
	chmod 0755 $(DESTDIR)$(LIBEXECDIR)/quasar/quasar-exec
	$(SUBST) $(HERE)/binfmt/quasar-macho.conf.in > $(DESTDIR)$(BINFMTDIR)/quasar-macho.conf
	$(SUBST) $(HERE)/binfmt/quasar-macho.in > $(DESTDIR)$(DATADIR)/binfmts/quasar-macho
	chmod 0644 $(DESTDIR)$(BINFMTDIR)/quasar-macho.conf $(DESTDIR)$(DATADIR)/binfmts/quasar-macho

test:
	@test -n "$(QUASAR)" && test -n "$(SDK)" || { echo "set QUASAR and SDK (see the header of this Makefile)" >&2; exit 2; }
	sh $(HERE)/tests/run.sh $(abspath $(QUASAR)) $(abspath $(SDK)) $(abspath $(or $(WORK),build/integration-test))
