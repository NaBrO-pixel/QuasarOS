# The QuasarOS disk image

Milestone I4 of the integration (INTEGRATION.md). The image is a bootable
disk image of Debian 13 with Quasar installed. Write it to a disk or use it
in a virtual machine.

What it is not:
- **Not an installer.** No program copies the system from live media onto
  another disk; you write the image itself to the target disk (§7).
- **A first desktop only.** It boots to a login screen and the QuasarOS
  Wayland session (`docs/DESKTOP.md` D2), with network and sound controls
  (D3), QuasarOS Settings (D4) and QuasarOS Files (D5).
- **No change to what Quasar can run.** That is still small x86_64
  command-line Mach-O programs within the documented subsets.

## 1. Contents

Everything except the files in the table below comes from stock Debian 13
packages:
- mmdebstrap's `important` variant, Debian's standard base system;
- `linux-image-amd64`, Debian's kernel;
- `systemd-sysv` and `udev`;
- `systemd-boot`, the boot loader;
- `systemd-resolved` and `systemd-repart`;
- `dbus`;
- `libpam-systemd`, so that logins get a systemd user manager (the
  desktop's user units need one);
- `network-manager`, `wpasupplicant` and `polkitd`: the network, Wi-Fi,
  and the logged-in user's right to change connections
  (`docs/DESKTOP.md` DD-7);
- the packages `quasar-emulator`, `quasar-integration`, `quasar-desktop`
  and `quasaros-session` (`docs/DESKTOP.md` D1, D2). `quasaros-session`
  brings in its Debian dependencies: labwc, waybar, mako, foot,
  swaybg, greetd and tuigreet, with Mesa, GTK 3 and Xwayland through their
  own dependencies.

`quasar-sdk` is left out because it pulls in clang and lld, about 400 MB.
`config/image/image.conf` lists the packages. `manifest.txt`, written
next to the image, lists every installed package with its version
(377 packages in the verified build; 169 before the session was added).

No Debian file is replaced or diverted. The kernel, glibc, systemd and
dpkg/APT are Debian's. The files QuasarOS adds are not owned by any
package:

| File | Source | Purpose |
|---|---|---|
| `/etc/hostname`, `/etc/hosts` | build script | host name `quasaros` |
| `/etc/fstab` | build script | root and ESP by partition UUID; `x-systemd.growfs` on the root |
| `/etc/kernel/cmdline`, `entry-token`, `install.conf` | build script | how `kernel-install` writes boot entries, now and on kernel updates |
| `/etc/repart.d/50-root.conf` | `config/image/overlay` | grow the root partition to the disk |
| `/etc/systemd/system/quasaros-firstboot.service` | `config/image/overlay` | root password on first boot (§4) |
| `/etc/systemd/system-preset/80-quasaros.preset` | `config/image/overlay` | keep systemd-networkd off when the first boot applies the presets (§4) |
| `/etc/locale.conf` | `config/image/overlay` | `LANG=C.UTF-8`, so that the desktop's programs get UTF-8 without the `locales` package (glibc has `C.UTF-8` built in); `/etc/default/locale` is systemd's link to it |
| ESP `loader/loader.conf` | `boot/loader.conf` | systemd-boot menu: 3 s timeout, no editor |

The image keeps Debian's name in `/etc/os-release` and in the boot menu.
Changing it would mean replacing a file owned by `base-files`. QuasarOS
branding belongs to the desktop stage, which has to do it the Debian way
(a package that diverts the file).

## 2. Disk layout and boot

- **Disk:** GPT, 1 MiB aligned, `quasaros-amd64.img`, 3330 MiB.
  1. **ESP:** 256 MiB FAT32, mounted at `/efi`. It holds systemd-boot
     (`EFI/BOOT/BOOTX64.EFI` and `EFI/systemd/`), the loader
     configuration, one Boot Loader Specification entry per kernel
     (`loader/entries/quasaros-<version>.conf`), and the kernel and initrd
     (`quasaros/<version>/`).
  2. **Root:** 3 GiB ext4, labelled `quasaros-root`. Its type is the
     discoverable-partitions GUID for x86-64 roots.
- **Boot path:** UEFI firmware → systemd-boot → Debian's kernel and initrd
  (initramfs-tools) → systemd. The root is named by `root=PARTUUID=...`.
- **Console:** kernel and boot messages go to the screen and to the first
  serial port (`loglevel=4 console=ttyS0,115200 console=tty0`). The
  kernel's notices, such as the audit log, are left out (`loglevel=4`),
  because they would be drawn over the login screen. A text login prompt
  appears on the serial port.
- **Login screen:** greetd shows tuigreet on virtual terminal 7 and starts
  the QuasarOS session (`docs/DESKTOP.md` DD-5). The image has no user
  account besides root, so create one before logging in (§7).
- **Kernel updates:** `bootctl is-installed` is true, so Debian's
  `zz-systemd-boot` hook runs `kernel-install`, which writes the new
  kernel and its entry to the ESP.
- **Fixed identifiers:** the partition and file-system UUIDs are fixed, in
  `image.conf`. Every machine installed from the image shares them, as with
  any disk image.
- **Build:** the image is built without loop devices. `mkfs.ext4 -d` and
  mtools fill the file systems from directories; sfdisk and dd assemble
  the disk.

## 3. Building

```bash
sudo sh quasar/packaging/build-in-chroot.sh CHROOT NOVAC_SRC build/packages
```

```bash
sudo sh scripts/image-in-chroot.sh CHROOT build/packages build/image
```

- **Requirements:** `CHROOT` is the Debian 13 tree from
  `quasar/packaging/README.md`, with these added: `mmdebstrap dosfstools
  mtools fdisk e2fsprogs ovmf qemu-system-x86`.
- **Network:** the build downloads Debian packages from `IMAGE_MIRROR`.
- **What `image-in-chroot.sh` does:**
  1. checks that bad input is refused;
  2. builds the image;
  3. builds it again and compares the two builds;
  4. boots the image in QEMU twice (§5);
  5. copies `quasaros-amd64.img`, `manifest.txt`, `SHA256SUMS` and the
     logs to `build/image`.

`scripts/build-image.sh DEBDIR OUTDIR` is the builder on its own. It must
run as root in a Debian 13 system and changes nothing outside a temporary
directory and `OUTDIR`. Every setting in `image.conf` can be overridden
from the environment.

## 4. First boot

- `/etc/machine-id` is `uninitialized` (machine-id(5)), so the first boot
  is a first boot. An empty file would not be: the first test build
  showed that `ConditionFirstBoot` was then false.
- Because it is a first boot, systemd also applies the unit presets
  (systemd.preset(5)) to every unit. systemd's own `90-systemd.preset`
  enables systemd-networkd; the overlay's
  `/etc/systemd/system-preset/80-quasaros.preset` disables it and keeps
  NetworkManager enabled. The first D3 test run found networkd running
  next to NetworkManager because this file was missing.
- systemd sets the machine ID. `systemd-boot-random-seed` writes a new
  random seed; the image ships none.
- systemd-repart grows the root partition to the end of the disk, and
  systemd-growfs grows the file system.
- **Root password.** Debian ships root locked (`*`) with an
  `/etc/shadow`, so Debian's `systemd-firstboot.service` skips the root
  password. `quasaros-firstboot.service` then runs `systemd-firstboot
  --force --prompt-root-password`, only while root is still locked:
  - with a screen and keyboard, it asks on the console (`tty0`);
  - without one, pass the password as the credential
    `passwd.hashed-password.root` or `passwd.plaintext-password.root`,
    for example with QEMU's `-smbios type=11,value=io.systemd.credential:passwd.plaintext-password.root=...`.

  A headless machine without the credential waits at the prompt. The
  interactive prompt itself is **not tested** automatically: the test can
  only drive the serial port, and the prompt is on the screen. The
  credential path is tested.
- **Network:** NetworkManager configures wired interfaces with DHCP on its
  own (no configuration file is added); systemd-resolved handles DNS.
  Until D3 the image used systemd-networkd, with a `.network` file of its
  own. Debian's ifupdown is also installed, as
  part of the `important` set, and configures only the loopback interface.

## 5. Tests

| Script | What it checks |
|---|---|
| `tests/image/refusals.sh` | the builder refuses missing arguments (status 2), a missing or duplicated package, and a root size too small for the system (status 1, each with its reason); a refused build leaves no output and no work directory |
| `scripts/image-in-chroot.sh` step 3 | two builds with the same `SOURCE_DATE_EPOCH` are bit-for-bit identical |
| `tests/image/run.sh` | boots a copy of the image, enlarged to 4.5 GiB, in QEMU with OVMF (UEFI), twice |

`run.sh` passes the image three systemd credentials through QEMU's SMBIOS
type 11, so the image itself carries no test hooks:
- a unit that runs `guest-checks.sh` from a second, read-only disk;
- a drop-in that starts that unit;
- a random root password.

The results come back on the second serial port.

**Both boots check:**
- the system reaches `running` with no failed unit;
- UEFI and systemd-boot were the boot path;
- the root is the image's partition;
- the ESP is mounted, `bootctl is-installed` succeeds, the running kernel
  has an entry, and a random seed was created;
- host name, machine ID, and that the root password is the credential's
  (and another password is not);
- the root file system grew to the disk;
- the DHCP address and systemd-resolved;
- apt has only Debian's sources, `dpkg --audit` and `apt-get check` are
  clean, the Quasar packages are installed and the SDK is not;
- Quasar: `quasar version`, `quasar doctor`, `quasar run` of a program
  built with the SDK, the same program started directly through
  binfmt_misc, and `quasar list` and `quasar open` of a bundle in
  `/usr/local/lib/quasar/Applications`;
- an Objective-C bundle, `Notes.app` (`tests/image/notes.m`: classes,
  ARC, blocks, Foundation's collections, a caught NSRangeException, a
  default kept in FD-4's `Preferences`, a repeating timer in the run
  loop, a file written to and read from `Application Support`),
  built with the packaged SDK: `quasar list` shows it and `quasar open`
  runs it as root, with the expected output and report file; in the
  desktop session (after the Files checks, so that the lists in earlier
  screen dumps are unchanged) it gets a launcher entry, QuasarOS
  Launcher starts it in foot under its app ID, it writes its report,
  owned by the user, to the user's home, and its entry goes when it is
  removed (docs/OBJC_RUNTIME.md, milestone O7); as root, its defaults
  file and its file are under `~/.local/share/quasar/Library`, and in the
  session its file belongs to the user (FOUNDATION.md F8);
- an AppKit bundle, `Checklist.app` (the SDK's `samples/objc/checklist.m`
  built with the packaged SDK; APPKIT.md A10): `quasar list` shows it as
  graphical and its entry has `Terminal=false` (DESKTOP.md DD-12);
  QuasarOS Launcher starts it with `quasar run` and no terminal; the
  dock lists its window under its entry, matched by the app ID
  `quasar.org.quasaros.test.checklist` that AppKit gives it, running and
  active; the host types
  three items into it and clicks two check boxes and the Remove Done
  button, answers the sheet with Return and quits it with Ctrl+Q
  (Command-Q, APPKIT.md AO-1); started again offscreen, it finds in its
  defaults (owned by the user) the one item left; the screen dump
  `checklist-dark` (boot 1) or `checklist-light` (boot 2) shows the
  window in the session's appearance;
- desktop entries: root's user manager is started, the packaged
  `quasar-app-entries` units are active, the entry for the bundle appears
  after it is copied in (the directory is created at that point, so the
  path unit's watch on a missing directory is covered), it starts
  `/usr/bin/quasar`, and it goes when the bundle is removed.
- the desktop session (`docs/DESKTOP.md` D2):
  - greetd runs with QuasarOS's configuration, and tuigreet as `_greetd`;
  - a user (`ada`, created on the first boot) logs in through the login
    screen with keys typed by the host;
  - labwc runs in a logind session on `seat0`;
  - `quasaros-session.target` and the panel, notification and wallpaper
    units are active;
  - Debian's own `waybar.service` and `mako.service` are skipped in the
    session, and one panel and one notification daemon run;
  - labwc's `XDG_CONFIG_DIRS` starts with the user's appearance link, and
    the link points to the expected appearance;
  - foot accepts its configuration, and fuzzel is not installed (QuasarOS
    Launcher replaced it in D6);
  - the bundle's entry is in the user's launcher entries;
  - a notification sent over D-Bus is accepted and shown by mako;
  - Super+Space opens QuasarOS Launcher and a second Super+Space closes
    it; typing `hello` and Enter starts the macOS program with `quasar
    run` in foot under the app ID `quasar.org.quasaros.test.hello`, the
    launcher closes, and the start is counted (once per boot); the
    launcher's dump shows its list in the appearance's colours with the
    found row selected.
- QuasarOS Dock (`docs/DESKTOP.md` D7):
  - `quasaros-dock.service` is active and the panel has no task list;
  - the test bundle is pinned (boot 1) and the pin is kept (boot 2), and
    `quasaros-dock --items` lists Files, Foot and Settings (the system's
    pins) and Hello, running and active;
  - clicks with the pointer on Hello's button minimise its window and
    show it again (active); once its window is closed, a click starts it
    as the launcher does (`quasar run` in foot under its app ID), and the
    dock follows the window;
  - a right click on Files' button opens its menu, and a click on Open
    starts Files.
- system controls (`docs/DESKTOP.md` D3):
  - NetworkManager is active and connected, systemd-networkd is not, and
    systemd-resolved has the DNS server from DHCP;
  - Super+N opens Settings on its Network page (D4), its "Advanced"
    button (Alt+A) opens nmtui, and Super+Q closes each window;
  - a command typed into a terminal of the session shows that the user
    may control the network (polkit);
  - PipeWire, WirePlumber and `pipewire-pulse` run for the user, and the
    emulated sound card (QEMU's Intel HDA) is the default output;
  - the volume keys change the volume by 5%, and the mute key mutes and
    unmutes;
  - Super+A opens Settings on its Sound page (D4); its Mute button
    (Alt+M) mutes and unmutes, and "Advanced" (Alt+A) opens pulsemixer;
  - the panel shows a muted output and a lost network connection;
  - a bundle copied in while the user is logged in gets an entry and a
    notification ("New application", from Quasar; mako's `makoctl list`
    shows only the summary and the sender, and the screen dump shows the
    text that names the bundle); its entry goes when it is removed, so
    the second boot installs it afresh.
- QuasarOS Settings (`docs/DESKTOP.md` D4):
  - `quasaros-settings --print` agrees with the system: every network
    device NetworkManager has (and its address), every saved connection,
    the default sound output, its volume and muting, every display the
    kernel reports connected, the installed bundle, the system's name,
    the package's version and the kernel;
  - `--set-display` changes the display's mode, as `wlr-randr` then
    reports, and back, and saves the choice; a mode the display does not
    have is refused;
  - Settings opens on the Applications page, and its Open button (Alt+O)
    starts the macOS program through Quasar;
  - Super+I opens Settings.
- QuasarOS Files (`docs/DESKTOP.md` D5):
  - the session names its desktop `QuasarOS`, and the first folder of its
    `XDG_CONFIG_DIRS` makes Files the default for folders (the image has
    no `gio` command; the package test asks GLib itself);
  - `quasaros-files --list` shows the test bundle as a macOS
    application; `--copy` copies it into the user's applications folder,
    where Quasar finds it, and a second copy gets a free name; `--trash`
    moves both to the freedesktop.org trash, and the launcher entry stays
    for the system's copy;
  - Super+E opens Files; Ctrl+L, a typed folder and Enter go there,
    Enter opens the Applications folder in its first row, and Enter on
    the bundle starts it with `quasar run` in foot.

The host takes screen dumps at the guest's request: the login screen, the
desktop, the notification, the launcher, the application, the network and
sound pages of Settings, the muted and offline panel, the
new-application notice, Settings' Appearance and Applications pages,
Files at the home folder, the dock and its menu, and the Objective-C
application's window (`objc-*`, not compared: the text is checked
through the report file).
It checks
the following pixels against `desktop/session/palette`:
- the panel's colour (within 3 per channel);
- the wallpaper's colour near its darkest corner (within 16);
- the notification's background (within 3);
- whether the panel shows text in the URGENT colour (within 24): not on
  the normal desktop, yes when muted and when offline;
- the Settings window's page and sidebar colours (within 3), from the
  appearance's `settings.css`, on each of its four dumps;
- the background of the Files list (within 3), from the same style sheet.
- the launcher's list (within 3), from the same style sheet, and that its
  selected row is not the list's colour;
- the dock's bar and its active button (within 3), from the same style
  sheet.

**How the guest drives the keyboard and the screen.** The guest prints
`HOST type TEXT`, `HOST key KEYS`, `HOST sleep N`, `HOST screendump NAME`
or `HOST click X Y [BUTTON]` on its check port. `run.sh` carries the
request out through QEMU's monitor (`sendkey`, `screendump`) or, for
clicks, its QMP pipe (`input-send-event`: a USB tablet's absolute
position, scaled from the 1280x800 screen to 0-32767, then the button
down and up). It then answers `done REQUEST` on the guest's
third serial port, a pipe. The guest waits for that answer, so each dump
shows the screen at the point where it was requested.

**The first boot also checks:**
- that the first-boot unit ran;
- that Settings' Light button (Alt+L) switches the user to the light
  appearance and restarts the panel. The host then checks the light
  desktop's pixels and that the open Settings window turned light;
- saves a display choice (a mode other than the current one) for the
  next login.

**The second also checks:**
- that the machine ID and root password were kept, and that the first-boot
  unit was skipped;
- that the login screen remembers the user;
- that the session starts in the light appearance chosen on the first
  boot;
- that `quasaros-displays.service` applied the saved display choice at
  login (then Settings sets the display's preferred mode again, for the
  screen dumps);
- that Super+T switches the appearance (to dark, at the end).

**Verification record.** One run of `scripts/image-in-chroot.sh` on the
tree as committed with this record, with the packages built by
`quasar/packaging/build-in-chroot.sh` from the same tree (record in
`quasar/packaging/README.md` §4). The host was an x86_64 container
without KVM, so QEMU ran in software (TCG).

| Step | Result |
|---|---|
| Refusal tests | 7 passed, 0 failed |
| Image | 3330 MiB raw GPT image, 433 packages (Debian 13 kernel 6.12.117-1, systemd 257.13-1~deb13u1, labwc 0.8.3-1, waybar 0.12.0-1, greetd 0.10.3-4, NetworkManager 1.52.1-1, WirePlumber 0.5.8-2, GTK 4.18.6+ds-2, gtk4-layer-shell 1.0.4-2, wlr-randr 0.4.1-1, no fuzzel; quasar-emulator, quasar-integration, quasar-desktop and quasaros-session 0.1.0~dev) |
| Reproducibility | two builds with SOURCE_DATE_EPOCH=1797712131 identical (SHA-256 2f45ac88…e91c60) |
| Boot 1 (guest checks) | 161 passed, 0 failed |
| Boot 2 (guest checks) | 165 passed, 0 failed |
| Host-side checks | 49 passed, 0 failed (both boots powered off by themselves; the panel, wallpaper and notification pixels of the dark and light dumps; the URGENT colour in the panel of the desktop, muted and offline dumps; the Settings window's colours in its Appearance, Network, Sound and Applications dumps of both boots and after switching to light; the Files list's colour in both appearances; the launcher's list and selected row in both appearances; the dock's bar and active button in both appearances; login prompt on the serial console) |

**Findings of the Dock checks (D7)** are listed in `docs/DESKTOP.md`
§10. The one about the image test itself: it had no pointer; QEMU now
gives the guest a USB tablet, driven through QMP.

**Findings of the Launcher checks (D6)** are listed in `docs/DESKTOP.md`
§9. None was about the image itself.

**Findings of the Files checks (D5)** are listed in `docs/DESKTOP.md` §8.
None was about the image itself.

**Findings of the Settings checks (D4)** are listed in
`docs/DESKTOP.md` §7. The one about the image itself: QEMU's standard
VGA has 16 MiB of video memory, too little for the double buffers of
its largest modes, so the test switches to a smaller mode.

**Findings of the system control checks (D3)** are listed in
`docs/DESKTOP.md` §6. The one about the image itself: systemd-networkd
ran next to NetworkManager, because the first boot applies systemd's
presets (§4).

**Findings of the session checks (D2).** The first runs found the following,
each fixed before the run above:
- `/etc/default/locale` is a link that systemd creates to
  `/etc/locale.conf`, and copying the overlay through it failed. The
  overlay now provides `/etc/locale.conf`.
- Debian's `waybar.service` and `mako.service` would have run a second
  panel and notification daemon (`docs/DESKTOP.md` DD-5).
- Kernel audit messages were drawn over the login screen. Fixed with
  `loglevel=4`.
- The harness dropped the last character it typed.
- Its requests ran behind the guest, so a dump could show a later moment.
  Requests are now answered, and the guest waits for the answer (§5).

The first run of the desktop entry checks (D1) found that root's user
manager could not start: the image lacked `libpam-systemd`, so `pam_systemd.so` was
missing and no systemd user manager could run for any user. The package was
added (§3), and the run above is the one after that change.

## 6. Reproducibility

With `SOURCE_DATE_EPOCH` set, the builder:
- sets every file's time to it (clamping later times);
- passes it to mke2fs (`E2FSPROGS_FAKE_TIME`);
- runs `mkfs.vfat --invariant`;
- copies the ESP with its times (`mcopy -m`).

The identifiers are fixed. Two builds from the same packages are then
identical, as checked above.

The packages are whatever the mirror serves at build time. To rebuild an
old image, point `IMAGE_MIRROR` at a snapshot.debian.org URL from that
time. That is planned and **not tested yet**.

## 7. Using the image

In QEMU (UEFI firmware from the `ovmf` package):

```bash
cp /usr/share/OVMF/OVMF_VARS_4M.fd vars.fd
```

```bash
qemu-system-x86_64 -machine q35 -m 2048 -smp 2 -enable-kvm \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive if=pflash,format=raw,file=vars.fd \
  -drive file=quasaros-amd64.img,format=raw,if=virtio \
  -nic user,model=virtio-net-pci
```

The image has only the root account. To use the desktop, log in as root on
a text console (Ctrl+Alt+F2, or the serial port) and create a user, for
example with `adduser NAME`; the login screen then accepts it.

On a machine: write the image to a whole disk (`dd if=quasaros-amd64.img
of=/dev/sdX bs=4M conv=fsync`; this erases the disk) and boot it in UEFI
mode. The first boot grows the system to the disk's size.

## 8. Decisions and alternatives

**ID-8. How the system image is built** (INTEGRATION.md §3).
- **Options:**
  1. live-build: a Debian Live ISO.
  2. debos or vmdb2.
  3. debian-installer or Calamares media that install to a disk.
  4. mmdebstrap and a short script that assembles a disk image.
- **Choice:** (4). mmdebstrap is Debian's own tool. The script needs no
  loop device, no virtual machine and no daemon, so it runs in the same
  chroot as the package build. A disk image can be booted and tested
  directly, which an installer cannot without a second, scripted install
  step.
- **Why not the others:** (1) gives a live system, not an installed one,
  and an installer is still needed. (2) needs loop devices, or KVM through
  fakemachine, and neither is available here. (3) is the planned
  installer (§9).

**Boot loader.**
- **Options:** GRUB, or systemd-boot.
- **Choice:** systemd-boot. It is configured by plain files on the ESP,
  and Debian's `kernel-install` integration keeps them current.
- **Trade-off:** systemd-boot is UEFI-only. GRUB would be needed for BIOS
  machines.

## 9. Not done yet

- An installer (live media that installs to a chosen disk). Planned.
- BIOS (legacy) boot: the image boots with UEFI only.
- Secure Boot. Debian's signed systemd-boot is installed, but there is no
  shim, and Secure Boot is not tested.
- A kernel update inside the installed system. Its precondition is tested
  (`bootctl is-installed`), but an actual upgrade is not.
- The interactive root-password prompt (§4).
- Rebuilding from a snapshot mirror (§6).
- Publishing images, and their signatures. This depends on the same owner
  decisions as the APT repository (INTEGRATION.md §4).
- arm64.
