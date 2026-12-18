# QuasarOS desktop components (README.md). Run from this directory or with
# `make -C desktop`.
#
# Needs: GNU make, NovaC's `ncc`, glibc, sed and, for quasaros-settings and
# quasaros-files, GTK 4 (Debian: libgtk-4-dev), for quasaros-launcher
# also gtk4-layer-shell (libgtk4-layer-shell-dev), and for quasaros-dock
# and quasaros-windows libwayland-client (libwayland-dev). Everything is
# written under $(OUT).
#
#   make            build quasar-app-entries, quasaros-theme, quasaros-settings,
#                   quasaros-files, quasaros-launcher, quasaros-windows,
#                   quasaros-dock and the two appearance variants of the
#                   session (session/)
#   make test QUASAR=path/to/quasar
#                   unit tests, tests/run.sh, tests/theme.sh,
#                   tests/session.sh, tests/units.sh, tests/settings.sh,
#                   tests/files.sh and tests/launcher.sh
#                   (QUASAR defaults to the emulator's build,
#                   ../quasar/emulator/build/out/quasar)
#   make test-windows
#                   test_toplevels, test_dock, tests/windows.sh and
#                   tests/dock.sh, which run quasaros-windows and
#                   quasaros-dock under their own headless labwc
#                   (needs labwc, foot and dbus-run-session)
#   make install    install-entries, install-session, install-settings,
#                   install-files, install-launcher and install-dock under
#                   $(DESTDIR)$(PREFIX)
#   make clean

NCC ?= ncc
OUT ?= build/out
NCFLAGS ?= -O2
PREFIX ?= /usr/local
BINDIR ?= $(PREFIX)/bin
SBINDIR ?= /usr/sbin
LIBEXECDIR ?= $(PREFIX)/libexec
DATADIR ?= $(PREFIX)/share
MANDIR ?= $(DATADIR)/man
SYSCONFDIR ?= $(PREFIX)/etc
# systemd reads units from /usr/lib/systemd/{user,system} and, for local
# installs, /usr/local/lib/systemd/{user,system} (systemd.unit(5)).
USERUNITDIR ?= $(PREFIX)/lib/systemd/user
SYSTEMUNITDIR ?= $(PREFIX)/lib/systemd/system
# The directory holding the quasar program the entry units run.
QUASAR_BINDIR ?= $(BINDIR)
# The package applications directory Quasar searches for that program
# (quasar/emulator/docs/APPLICATIONS.md): <install>/lib/quasar/Applications.
QUASAR_PKGAPPS ?= $(abspath $(QUASAR_BINDIR)/..)/lib/quasar/Applications

HERE := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
# NovaC module root: modules are named desktop.<dir>.<file>.
ROOT := $(abspath $(HERE)/..)
NC := $(NCC) -Werror $(NCFLAGS) --module-path $(ROOT)
QUASAR ?= $(ROOT)/quasar/emulator/build/out/quasar
SUBST = sed -e 's|@BINDIR@|$(BINDIR)|g' -e 's|@SBINDIR@|$(SBINDIR)|g' -e 's|@LIBEXECDIR@|$(LIBEXECDIR)|g' \
	-e 's|@SYSCONFDIR@|$(SYSCONFDIR)|g' -e 's|@QUASAR_BINDIR@|$(QUASAR_BINDIR)|g' -e 's|@QUASAR_PKGAPPS@|$(QUASAR_PKGAPPS)|g'

COMMON := $(wildcard $(HERE)/common/*.nc)
ENTRIES := $(wildcard $(HERE)/entries/*.nc) $(COMMON)
THEME := $(wildcard $(HERE)/theme/*.nc) $(COMMON)
GTK := $(wildcard $(HERE)/gtk/*.nc)
SETTINGS := $(wildcard $(HERE)/settings/*.nc) $(GTK) $(HERE)/entries/entry.nc $(HERE)/theme/theme.nc $(COMMON)
FILES := $(wildcard $(HERE)/files/*.nc) $(GTK) $(HERE)/theme/theme.nc $(COMMON)
WAYLAND := $(wildcard $(HERE)/wayland/*.nc)
LAUNCHER := $(wildcard $(HERE)/launcher/*.nc) $(GTK) $(HERE)/entries/entry.nc $(HERE)/files/system.nc \
	$(HERE)/files/model.nc $(HERE)/theme/theme.nc $(COMMON)
DOCK := $(wildcard $(HERE)/dock/*.nc) $(LAUNCHER) $(WAYLAND)
# quasaros-settings and quasaros-files call GTK 4 directly (gtk/gtk.nc,
# DD-9, DD-10).
GTK_LIBS ?= -lgtk-4 -lgobject-2.0 -lgio-2.0 -lglib-2.0
# quasaros-launcher also uses gtk4-layer-shell (gtk/layer.nc, DD-11),
# linked before GTK so that it is loaded before libwayland-client.
LAYER_LIBS ?= -lgtk4-layer-shell
# desktop/wayland speaks wlr-foreign-toplevel-management through
# libwayland-client (DD-11).
WAYLAND_LIBS ?= -lwayland-client

# The session's appearance: every template in session/xdg is filled once
# per palette in session/palette (NAME=#rrggbb gives @NAME@ and, without
# the '#', @NAME_RAW@).
S := $(HERE)/session
VARIANTS := dark light
TEMPLATES := labwc/rc.xml labwc/menu.xml waybar/config.jsonc waybar/style.css mako/config \
	foot/foot.ini quasaros/wallpaper.svg quasaros/settings.css quasaros-mimeapps.list
GEN := $(OUT)/session
UNITS := quasaros-panel.service quasaros-notifications.service quasaros-wallpaper.service

.PHONY: all test test-windows install install-entries install-session install-settings install-files install-launcher install-dock clean check-ncc

all: $(OUT)/quasar-app-entries $(OUT)/quasaros-theme $(OUT)/quasaros-settings $(OUT)/quasaros-files $(OUT)/quasaros-launcher $(OUT)/quasaros-windows $(OUT)/quasaros-dock $(GEN)/stamp

check-ncc:
	@command -v $(NCC) >/dev/null 2>&1 || { echo "error: '$(NCC)' not found; build NovaC and set NCC=/path/to/ncc" >&2; exit 1; }

$(OUT)/quasar-app-entries: $(ENTRIES) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $(HERE)/entries/main.nc -o $@

$(OUT)/quasaros-theme: $(THEME) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $(HERE)/theme/main.nc -o $@

$(OUT)/quasaros-settings: $(SETTINGS) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $(HERE)/settings/main.nc $(GTK_LIBS) -o $@

$(OUT)/quasaros-files: $(FILES) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $(HERE)/files/main.nc $(GTK_LIBS) -o $@

$(OUT)/test_files: $(HERE)/tests/test_files.nc $(FILES) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $< -o $@

# quasaros-launcher (D6): the window and the command-line modes.
$(OUT)/quasaros-launcher: $(LAUNCHER) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $(HERE)/launcher/main.nc $(LAYER_LIBS) $(GTK_LIBS) -o $@

# quasaros-windows (D7a): the compositor's window list on the command
# line, to test desktop/wayland; built and tested, not installed.
$(OUT)/quasaros-windows: $(WAYLAND) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $(HERE)/wayland/main.nc $(WAYLAND_LIBS) -o $@

$(OUT)/test_toplevels: $(HERE)/tests/test_toplevels.nc $(WAYLAND) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $< -o $@

# quasaros-dock (D7): the window and the command-line modes.
$(OUT)/quasaros-dock: $(DOCK) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $(HERE)/dock/main.nc $(LAYER_LIBS) $(GTK_LIBS) $(WAYLAND_LIBS) -o $@

$(OUT)/test_dock: $(HERE)/tests/test_dock.nc $(DOCK) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $< -o $@

$(OUT)/test_launcher: $(HERE)/tests/test_launcher.nc $(LAUNCHER) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $< -o $@

$(OUT)/test_settings: $(HERE)/tests/test_settings.nc $(SETTINGS) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $< -o $@

$(OUT)/test_entry: $(HERE)/tests/test_entry.nc $(ENTRIES) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $< -o $@

$(OUT)/test_theme: $(HERE)/tests/test_theme.nc $(THEME) | check-ncc
	@mkdir -p $(OUT)
	$(NC) $< -o $@

$(GEN)/stamp: $(addprefix $(S)/xdg/,$(TEMPLATES)) $(S)/themes/themerc $(wildcard $(S)/palette/*.env)
	rm -rf $(GEN)
	set -e; for v in $(VARIANTS); do \
	    p=$(S)/palette/$$v.env; \
	    { sed -n 's/^\([A-Z_]*\)=#\{0,1\}\(.*\)$$/s|@\1_RAW@|\2|g/p' $$p; \
	      sed -n 's/^\([A-Z_]*\)=\(.*\)$$/s|@\1@|\2|g/p' $$p; } > $(GEN).$$v.sed; \
	    for t in $(TEMPLATES); do \
	        mkdir -p $$(dirname $(GEN)/xdg/$$v/$$t); \
	        sed -f $(GEN).$$v.sed $(S)/xdg/$$t > $(GEN)/xdg/$$v/$$t; \
	    done; \
	    title=$$(sed -n 's/^VARIANT_TITLE=//p' $$p); \
	    mkdir -p $(GEN)/themes/QuasarOS-$$title/labwc; \
	    sed -f $(GEN).$$v.sed $(S)/themes/themerc > $(GEN)/themes/QuasarOS-$$title/labwc/themerc; \
	    rm $(GEN).$$v.sed; \
	done
	@# @DEFAULT_AUDIO_SINK@ is wpctl's name for the default output, not a variable.
	@if grep -rn '@[A-Z_]*@' $(GEN) | grep -v '@DEFAULT_AUDIO_SINK@'; then echo "error: unfilled template variables (above)" >&2; exit 1; fi
	touch $@

test: all $(OUT)/test_entry $(OUT)/test_theme $(OUT)/test_settings $(OUT)/test_files $(OUT)/test_launcher $(OUT)/test_toplevels $(OUT)/test_dock
	$(OUT)/test_entry
	$(OUT)/test_theme
	$(OUT)/test_settings
	$(OUT)/test_files
	$(OUT)/test_launcher
	$(OUT)/test_toplevels
	$(OUT)/test_dock
	@test -x "$(QUASAR)" || { echo "error: no quasar at $(QUASAR); build the emulator or set QUASAR" >&2; exit 2; }
	sh $(HERE)/tests/run.sh $(OUT)/quasar-app-entries $(abspath $(QUASAR)) $(abspath $(OUT))/entries-test
	sh $(HERE)/tests/theme.sh $(OUT)/quasaros-theme $(abspath $(GEN)) $(abspath $(OUT))/theme-test
	sh $(HERE)/tests/session.sh $(HERE) $(abspath $(GEN))
	sh $(HERE)/tests/units.sh $(HERE) $(OUT)/quasar-app-entries $(abspath $(QUASAR))
	sh $(HERE)/tests/settings.sh $(OUT)/quasaros-settings $(abspath $(OUT))/settings-test
	sh $(HERE)/tests/files.sh $(OUT)/quasaros-files $(abspath $(OUT))/files-test
	sh $(HERE)/tests/launcher.sh $(OUT)/quasaros-launcher $(abspath $(OUT))/launcher-test

# desktop/wayland and QuasarOS Dock against labwc (needs labwc, foot and
# dbus-run-session, which are not build dependencies).
test-windows: $(OUT)/quasaros-windows $(OUT)/quasaros-dock $(OUT)/test_toplevels $(OUT)/test_dock
	$(OUT)/test_toplevels
	$(OUT)/test_dock
	sh $(HERE)/tests/windows.sh $(OUT)/quasaros-windows $(abspath $(OUT))/windows-test
	sh $(HERE)/tests/dock.sh $(abspath $(OUT))/quasaros-dock $(abspath $(OUT))/quasaros-windows $(abspath $(OUT))/dock-test

install: install-entries install-session install-settings install-files install-launcher install-dock

# quasar-desktop: desktop entries for Quasar's applications (D1).
install-entries: $(OUT)/quasar-app-entries
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(MANDIR)/man1 $(DESTDIR)$(USERUNITDIR)
	install -m 0755 $(OUT)/quasar-app-entries $(DESTDIR)$(BINDIR)/quasar-app-entries
	install -m 0644 $(HERE)/man/quasar-app-entries.1 $(DESTDIR)$(MANDIR)/man1/quasar-app-entries.1
	for u in quasar-app-entries.service quasar-app-entries.path; do \
	    $(SUBST) $(HERE)/systemd/$$u.in > $(DESTDIR)$(USERUNITDIR)/$$u && chmod 0644 $(DESTDIR)$(USERUNITDIR)/$$u || exit 1; \
	done

# quasaros-session: the QuasarOS Wayland session (D2).
install-session: $(OUT)/quasaros-theme $(GEN)/stamp
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(LIBEXECDIR)/quasaros $(DESTDIR)$(MANDIR)/man1 \
	    $(DESTDIR)$(USERUNITDIR) $(DESTDIR)$(SYSTEMUNITDIR)/greetd.service.d $(DESTDIR)$(SYSCONFDIR)/quasaros \
	    $(DESTDIR)$(DATADIR)/quasaros/branding $(DESTDIR)$(DATADIR)/wayland-sessions $(DESTDIR)$(DATADIR)/themes
	install -m 0755 $(OUT)/quasaros-theme $(DESTDIR)$(BINDIR)/quasaros-theme
	$(SUBST) $(S)/bin/quasaros-session.in > $(DESTDIR)$(BINDIR)/quasaros-session
	$(SUBST) $(S)/bin/session-start.in > $(DESTDIR)$(LIBEXECDIR)/quasaros/session-start
	$(SUBST) $(S)/bin/component.in > $(DESTDIR)$(LIBEXECDIR)/quasaros/component
	chmod 0755 $(DESTDIR)$(BINDIR)/quasaros-session $(DESTDIR)$(LIBEXECDIR)/quasaros/session-start $(DESTDIR)$(LIBEXECDIR)/quasaros/component
	cp -R $(GEN)/xdg $(DESTDIR)$(DATADIR)/quasaros/
	cp -R $(GEN)/themes/. $(DESTDIR)$(DATADIR)/themes/
	find $(DESTDIR)$(DATADIR)/quasaros/xdg $(DESTDIR)$(DATADIR)/themes -type d -exec chmod 0755 {} + -o -type f -exec chmod 0644 {} +
	install -m 0644 $(S)/branding/quasaros-logo.svg $(DESTDIR)$(DATADIR)/quasaros/branding/quasaros-logo.svg
	$(SUBST) $(S)/quasaros.desktop.in > $(DESTDIR)$(DATADIR)/wayland-sessions/quasaros.desktop
	install -m 0644 $(S)/systemd/quasaros-session.target $(DESTDIR)$(USERUNITDIR)/quasaros-session.target
	for u in waybar mako; do install -D -m 0644 $(S)/systemd/stock-off.conf $(DESTDIR)$(USERUNITDIR)/$$u.service.d/quasaros.conf || exit 1; done
	for u in $(UNITS); do $(SUBST) $(S)/systemd/$$u.in > $(DESTDIR)$(USERUNITDIR)/$$u || exit 1; done
	$(SUBST) $(S)/greetd/greetd.toml.in > $(DESTDIR)$(SYSCONFDIR)/quasaros/greetd.toml
	$(SUBST) $(S)/greetd/quasaros.conf.in > $(DESTDIR)$(SYSTEMUNITDIR)/greetd.service.d/quasaros.conf
	chmod 0644 $(DESTDIR)$(DATADIR)/wayland-sessions/quasaros.desktop $(addprefix $(DESTDIR)$(USERUNITDIR)/,$(UNITS)) \
	    $(DESTDIR)$(SYSCONFDIR)/quasaros/greetd.toml $(DESTDIR)$(SYSTEMUNITDIR)/greetd.service.d/quasaros.conf
	install -m 0644 $(S)/man/quasaros-session.1 $(S)/man/quasaros-theme.1 $(DESTDIR)$(MANDIR)/man1/

# quasaros-settings (D4); in the quasaros-session package.
install-settings: $(OUT)/quasaros-settings
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(MANDIR)/man1 $(DESTDIR)$(USERUNITDIR) $(DESTDIR)$(DATADIR)/applications \
	    $(DESTDIR)$(DATADIR)/icons/hicolor/scalable/apps
	install -m 0755 $(OUT)/quasaros-settings $(DESTDIR)$(BINDIR)/quasaros-settings
	install -m 0644 $(HERE)/settings/quasaros-settings.1 $(DESTDIR)$(MANDIR)/man1/quasaros-settings.1
	install -m 0644 $(HERE)/settings/data/quasaros-settings.desktop $(DESTDIR)$(DATADIR)/applications/quasaros-settings.desktop
	install -m 0644 $(HERE)/settings/data/quasaros-settings.svg $(DESTDIR)$(DATADIR)/icons/hicolor/scalable/apps/quasaros-settings.svg
	$(SUBST) $(HERE)/settings/data/quasaros-displays.service.in > $(DESTDIR)$(USERUNITDIR)/quasaros-displays.service
	chmod 0644 $(DESTDIR)$(USERUNITDIR)/quasaros-displays.service

# quasaros-files (D5); in the quasaros-session package.
install-files: $(OUT)/quasaros-files
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(MANDIR)/man1 $(DESTDIR)$(DATADIR)/applications \
	    $(DESTDIR)$(DATADIR)/icons/hicolor/scalable/apps $(DESTDIR)$(DATADIR)/quasaros/files
	install -m 0755 $(OUT)/quasaros-files $(DESTDIR)$(BINDIR)/quasaros-files
	install -m 0644 $(HERE)/files/quasaros-files.1 $(DESTDIR)$(MANDIR)/man1/quasaros-files.1
	install -m 0644 $(HERE)/files/data/quasaros-files.desktop $(DESTDIR)$(DATADIR)/applications/quasaros-files.desktop
	install -m 0644 $(HERE)/files/data/quasaros-files.svg $(DESTDIR)$(DATADIR)/icons/hicolor/scalable/apps/quasaros-files.svg
	install -m 0644 $(HERE)/files/data/folder.svg $(HERE)/files/data/file.svg $(HERE)/files/data/application.svg \
	    $(DESTDIR)$(DATADIR)/quasaros/files/

# quasaros-launcher (D6); in the quasaros-session package. It has no
# desktop entry of its own: Super+Space, the panel and the menu start it.
install-launcher: $(OUT)/quasaros-launcher
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(MANDIR)/man1
	install -m 0755 $(OUT)/quasaros-launcher $(DESTDIR)$(BINDIR)/quasaros-launcher
	install -m 0644 $(HERE)/launcher/quasaros-launcher.1 $(DESTDIR)$(MANDIR)/man1/quasaros-launcher.1

# quasaros-dock (D7); in the quasaros-session package: the program, its
# user unit (wanted by quasaros-session.target) and the system's pinned
# list in $(SYSCONFDIR)/xdg/quasaros/dock.
install-dock: $(OUT)/quasaros-dock
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(MANDIR)/man1 $(DESTDIR)$(USERUNITDIR) $(DESTDIR)$(SYSCONFDIR)/xdg/quasaros
	install -m 0755 $(OUT)/quasaros-dock $(DESTDIR)$(BINDIR)/quasaros-dock
	install -m 0644 $(HERE)/dock/quasaros-dock.1 $(DESTDIR)$(MANDIR)/man1/quasaros-dock.1
	$(SUBST) $(HERE)/dock/data/quasaros-dock.service.in > $(DESTDIR)$(USERUNITDIR)/quasaros-dock.service
	chmod 0644 $(DESTDIR)$(USERUNITDIR)/quasaros-dock.service
	install -m 0644 $(HERE)/dock/data/dock $(DESTDIR)$(SYSCONFDIR)/xdg/quasaros/dock

clean:
	rm -rf $(OUT)
