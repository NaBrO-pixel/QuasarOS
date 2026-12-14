# Quasar Debian packages

How the QuasarOS packages of Quasar are built and tested. The decisions
behind them are in `../../docs/INTEGRATION.md`.

## 1. Packages

| Package | Arch | Built from | Installs |
|---|---|---|---|
| `novac` | amd64 | NovaC repository, `debian/` | `/usr/bin/ncc`, `/usr/lib/novac/{core,alloc,std}` |
| `quasar-emulator` | amd64 | this repository, `debian/` | `/usr/bin/quasar` |
| `quasar-sdk` | all | this repository | `/usr/lib/quasar/sdk`, `/usr/bin/quasar-cc`, `/usr/bin/quasar-ncc` (links) |
| `quasar-integration` | all | this repository | `/usr/libexec/quasar/quasar-exec`, `/usr/lib/binfmt.d/quasar-macho.conf`, `/usr/share/binfmts/quasar-macho` |

Each amd64 package also gets a `-dbgsym` package.

- **Debug symbols:**
  - `quasar` is built with `-g` (line tables).
  - `dh_dwz` is skipped, because dwz 0.15 does not read the DWARF 5
    `.debug_addr` section that ncc emits.
- **Dependencies:**
  - `quasar-sdk` depends on `clang-18` and `lld-18`.
  - `quasar-ncc` also needs `novac`, which is suggested, not required.

## 2. Building

On Debian 13 with the build dependencies installed, from each
repository's root:

```bash
dpkg-buildpackage -b -uc -us
```

`novac` must be installed before Quasar's package is built. Each build
runs its repository's test suite. `DEB_BUILD_OPTIONS=nocheck` skips it.

`build-in-chroot.sh CHROOT NOVAC_SRC [OUTDIR]` does the whole sequence in
a Debian 13 chroot, as root:
1. Builds `novac` and installs it.
2. Builds the Quasar packages.
3. Runs lintian.
4. Mounts binfmt_misc and runs the package tests (§3).

Logs and `.deb` files go to OUTDIR, by default `build/packages`, which is
not committed.

The chroot was made with:
```bash
debootstrap --variant=minbase --include=ca-certificates trixie CHROOT http://deb.debian.org/debian
```
Then these were installed in it:
- `build-essential`
- `debhelper`
- `llvm-18-dev`, `llvm-18`, `clang-18`, `lld-18`, `libclang-rt-18-dev`
- `python3`
- `lintian`
- `binfmt-support`

## 3. Package tests

`tests/installed.sh DEBDIR` runs in the Debian 13 system, as root. Run it
only in a disposable system. It checks:

1. That `dpkg` refuses to configure `quasar-sdk` while `quasar-emulator`
   is missing.
2. That the three packages install with `apt-get`.
3. `quasar version` and `quasar doctor`, which must report a usable host.
4. That `/usr/bin/quasar-cc` and `/usr/bin/quasar-ncc` build the SDK's C
   and NovaC samples, and that the installed `quasar` runs them.
5. With binfmt-support, binfmt_misc mounted:
   - the postinst registered `quasar-macho` with the right interpreter;
   - `./hello Ada` starts directly;
   - after `apt-get remove quasar-integration`, the rule is gone and the
     program no longer starts.
6. That after `apt-get purge` of all three, none of their files or
   directories remain, including binfmt-support's state in
   `/var/lib/binfmts`.

## 4. Verification record (milestone I1)

The record below is from 2026-12-14.

**Environment:** a Debian 13 (trixie) minbase chroot on an x86_64 Linux
6.18 host, with LLVM 18.1.8 and debhelper 13.24.2.

**Run:** the final run of `build-in-chroot.sh` built both repositories'
trees as committed with this record. The one exception was NovaC's
`debian/rules`, which got one more line afterwards: it removes a
duplicate `changelog.Debian`. That `novac` package was rebuilt with
`nocheck` and lintian rechecked.

| Step | Result |
|---|---|
| `novac` build: unit tests | 4479 checks passed |
| `novac` build: test programs (sanitizers) | 514 passed, 0 failed. Skipped: aarch64 and riscv64 (no cross toolchains or QEMU in the chroot), x86_64-novaris (no LibNovaC) |
| `novac` build: install tests | 10 passed |
| Quasar build: emulator unit tests | 718 checks in 13 programs, all passed |
| Quasar build: interop, CLI, Mach-O, program, framework, SDK tests | 1, 71, 49, 54, 17, 87 passed |
| Quasar build: install tests | 15 passed |
| Quasar build: integration tests | 30 passed, including the live binfmt_misc registration |
| Package tests (§3) | 27 passed, 0 failed |

Lintian 2.122 reports these, and nothing else:

| Finding | Packages | Status |
|---|---|---|
| E `bogus-mail-host` (Maintainer, Changed-By, changelog) | all | The `.invalid` placeholder addresses. Needs an owner decision (`../../docs/INTEGRATION.md` §4). |
| W `no-manual-page` | `ncc`, `quasar`, `quasar-cc`, `quasar-ncc` | Open: no manual pages yet. `--help` describes each command. |

## 5. Not covered

- **Real systems:**
  - The packages have not been installed on a booted Debian 13 system
    with systemd.
  - The chroot has no systemd. The systemd-binfmt path of the postinst
    is therefore untested, and only the binfmt-support path ran.
- **Upgrades:** there is only one version, so upgrades are not tested.
- **Architectures:** only amd64 is built. arm64 is not, because Quasar
  runs x86_64 guest code natively.
