# Installing the emulator

The emulator builds and runs from its build directory (`make`,
`build/out/quasar`). It can also be installed. That is what the QuasarOS
Debian packages do (`../../packaging/README.md`).

```
make NCC=/path/to/ncc install PREFIX=/usr/local [DESTDIR=/staging]
```

| Target | Installs |
|---|---|
| `install-emulator` | `$(PREFIX)/bin/quasar`, mode 0755, and `quasar(1)` in `$(PREFIX)/share/man/man1` |
| `install-sdk` | the SDK tree of `make sdk` under `$(PREFIX)/lib/quasar/sdk` (drivers 0755, everything else 0644), and links `$(PREFIX)/bin/quasar-cc` and `quasar-ncc` to its drivers; `quasar-cc(1)` and `quasar-ncc(1)` |
| `install` | both |

- `quasar` is one self-contained binary. Its runtime and framework
  implementations are linked into it (ARCHITECTURE.md), so nothing else
  is installed for it. It reads only its configuration file
  (`quasar config`).
- The SDK is installed whole, as built, so it stays relocatable
  (SDK.md §2). The drivers find it from their own location after
  following symbolic links, so `/usr/bin/quasar-cc` uses
  `/usr/lib/quasar/sdk`. `QUASAR_SDK` still overrides that.
- Files are installed in sorted order with fixed modes. Two installs of
  the same build are identical.

`make install-test` is part of `make test`. It runs `tests/install/run.sh`,
which:
1. Installs twice into `build/out/install-test`.
2. Checks:
   - the layout, modes and links;
   - that the manual pages (`docs/man/`) have no groff warnings and name
     every command and option of `quasar help` and of `quasar-ncc`'s
     usage;
   - that nothing else is installed;
   - that the two installs are identical.
3. Runs the installed `quasar`.
4. Builds the C and NovaC samples with the installed drivers through
   their `bin/` links, and runs them with the installed `quasar`.
5. Checks that a driver copied away from its SDK refuses to run
   (status 2).
