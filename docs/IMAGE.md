# The QuasarOS disk image

Milestone I4 of the integration (INTEGRATION.md). The image is a bootable
disk image of Debian 13 with Quasar installed. Write it to a disk or use it
in a virtual machine.

What it is not:
- **Not an installer.** No program copies the system from live media onto
  another disk; you write the image itself to the target disk (§7).
- **Not a desktop.** It boots to a text console. The desktop is the next
  stage (brief §11).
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
- the packages `quasar-emulator`, `quasar-integration` and
  `quasar-desktop` (`docs/DESKTOP.md` D1).

`quasar-sdk` is left out because it pulls in clang and lld, about 400 MB.
`config/image/image.conf` lists the packages. `manifest.txt`, written
next to the image, lists every installed package with its version
(169 packages in the verified build).

No Debian file is replaced or diverted. The kernel, glibc, systemd and
dpkg/APT are Debian's. The files QuasarOS adds are not owned by any
package:

| File | Source | Purpose |
|---|---|---|
| `/etc/hostname`, `/etc/hosts` | build script | host name `quasaros` |
| `/etc/fstab` | build script | root and ESP by partition UUID; `x-systemd.growfs` on the root |
| `/etc/kernel/cmdline`, `entry-token`, `install.conf` | build script | how `kernel-install` writes boot entries, now and on kernel updates |
| `/etc/systemd/network/80-quasaros-wired.network` | `config/image/overlay` | DHCP on wired interfaces (systemd-networkd) |
| `/etc/repart.d/50-root.conf` | `config/image/overlay` | grow the root partition to the disk |
| `/etc/systemd/system/quasaros-firstboot.service` | `config/image/overlay` | root password on first boot (§4) |
| ESP `loader/loader.conf` | `boot/loader.conf` | systemd-boot menu: 3 s timeout, no editor |

The image keeps Debian's name in `/etc/os-release` and in the boot menu.
Changing it would mean replacing a file owned by `base-files`. QuasarOS
branding belongs to the desktop stage, which has to do it the Debian way
(a package that diverts the file).

## 2. Disk layout and boot

- **Disk:** GPT, 1 MiB aligned, `quasaros-amd64.img`, 2306 MiB.
  1. **ESP:** 256 MiB FAT32, mounted at `/efi`. It holds systemd-boot
     (`EFI/BOOT/BOOTX64.EFI` and `EFI/systemd/`), the loader
     configuration, one Boot Loader Specification entry per kernel
     (`loader/entries/quasaros-<version>.conf`), and the kernel and initrd
     (`quasaros/<version>/`).
  2. **Root:** 2 GiB ext4, labelled `quasaros-root`. Its type is the
     discoverable-partitions GUID for x86-64 roots.
- **Boot path:** UEFI firmware → systemd-boot → Debian's kernel and initrd
  (initramfs-tools) → systemd. The root is named by `root=PARTUUID=...`.
- **Console:** kernel and boot messages go to the screen and to the first
  serial port (`console=ttyS0,115200 console=tty0`). Login prompts appear
  on both.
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
- **Network:** systemd-networkd configures wired interfaces with DHCP;
  systemd-resolved handles DNS. Debian's ifupdown is also installed, as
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
- desktop entries: root's user manager is started, the packaged
  `quasar-app-entries` units are active, the entry for the bundle appears
  after it is copied in (the directory is created at that point, so the
  path unit's watch on a missing directory is covered), it starts
  `/usr/bin/quasar`, and it goes when the bundle is removed.

**The first boot also checks** that the first-boot unit ran. **The second
also checks** that the machine ID and root password were kept and that the
first-boot unit was skipped.

**Verification record.** One run of `scripts/image-in-chroot.sh` on the
tree as committed with this record, with the packages built by
`quasar/packaging/build-in-chroot.sh` from the same tree (record in
`quasar/packaging/README.md` §4). The host was an x86_64 container
without KVM, so QEMU ran in software (TCG); each boot took about a minute.

| Step | Result |
|---|---|
| Refusal tests | 7 passed, 0 failed |
| Image | 2306 MiB raw GPT image, 169 packages (Debian 13 kernel 6.12.117-1, systemd 257.13-1~deb13u1, quasar-emulator, quasar-integration and quasar-desktop 0.1.0~dev) |
| Reproducibility | two builds with SOURCE_DATE_EPOCH=1797247620 identical (SHA-256 73e91294…eb7863d) |
| Boot 1 (guest checks) | 39 passed, 0 failed |
| Boot 2 (guest checks) | 41 passed, 0 failed |
| Host-side checks | 7 passed, 0 failed (both boots powered off by themselves; login prompt on the serial console) |

The first run of the desktop checks found that root's user manager could
not start: the image lacked `libpam-systemd`, so `pam_systemd.so` was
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
