# Where the studied nibs come from

APPKIT.md A9 learns the nib format from the compiled nibs of open-source
applications whose licences allow study (owner decision AO-3, AD-11).
This file lists every one: the release it was taken from, the archive's
SHA-256, its licence, and the source revision holding the `.xib` it was
compiled from. Fetched 2026-12-28. No nib of a proprietary application,
of Xcode, of Apple's SDKs or of Apple's own applications or frameworks is
used.

## Committed here (permissive licences)

The nibs below are redistributed with their `.xib` sources and their
licence text in the same directory, as those licences require.

### Sparkle 1.16.0 — `sparkle-1.16.0/` (keyed archives)

- Taken from VLC 3.0.24's macOS build (below), which builds Sparkle
  1.16.0 unpatched from the upstream archive (`contrib/src/sparkle/
  rules.mak` in VLC's tree at the 3.0.24 tag); its framework's
  `CFBundleShortVersionString` is 1.16.0.
- Files: `SUStatus.nib`, `en.lproj/SUAutomaticUpdateAlert.nib`,
  `en.lproj/SUUpdateAlert.nib`, `en.lproj/SUUpdatePermissionPrompt.nib`
  from `VLC.app/Contents/Frameworks/Sparkle.framework/Versions/A/Resources`.
- Sources: https://github.com/sparkle-project/Sparkle tag `1.16.0`,
  commit c0d45952a9487066eff8239780b78a2092b3b028: `Sparkle/SUStatus.xib`
  and `Sparkle/en.lproj/*.xib`, copied here beside the nibs.
- Licence: MIT (Sparkle's `LICENSE`, copied as `sparkle-1.16.0/LICENSE`;
  it also lists the external licences of parts of Sparkle that are not
  among these files).

### Sparkle 2.9.4 — `sparkle-2.9.4/` (NIBArchive)

- Taken from Cyberduck 9.7.0's build (below); its framework's
  `CFBundleShortVersionString` is 2.9.4 (`CFBundleVersion` 2059).
- Files: `SUUpdatePermissionPrompt.nib/keyedobjects-101300.nib` and
  `keyedobjects-110000.nib` from
  `Cyberduck.app/Contents/Frameworks/Sparkle.framework/Versions/B/Resources`.
- Source: https://github.com/sparkle-project/Sparkle tag `2.9.4`, commit
  b6496a74a087257ef5e6da1c5b29a447a60f5bd7:
  `Sparkle/SUUpdatePermissionPrompt.xib`, copied here.
- Licence: MIT (`sparkle-2.9.4/LICENSE`).

### Breakpad 0.1.3 — `breakpad-0.1.3/` (keyed archive)

- Taken from VLC 3.0.24's build (below):
  `VLC.app/Contents/Frameworks/Breakpad.framework/Versions/A/Resources/
  crash_report_sender.app/Contents/Resources/Breakpad.nib`.
- Source: VideoLAN's Breakpad snapshot
  http://download.videolan.org/pub/contrib/breakpad/breakpad-0.1.3.tar.gz
  (SHA-512 as listed in VLC's `contrib/src/breakpad/SHA512SUMS`, checked),
  with VLC's patch `0001-mac-client-Upgrade-Breakpad.xib-to-new-format.patch`
  applied as VLC's `rules.mak` does: the `Breakpad.xib` here is
  `src/client/mac/sender/Breakpad.xib` after that patch.
- Licence: BSD-3-Clause, Google Inc. (`breakpad-0.1.3/LICENSE`, the
  snapshot's `LICENSE`; it also covers parts not among these files).

## Fetched, not committed (GPL)

GPL allows redistribution with the corresponding source. Whether
QuasarOS's repository, which has no licence of its own yet, carries GPL
test files is for its owner to decide; until then these are fetched by
`fetch.sh DIR` from the projects' own servers, and the archives and each
extracted nib are checked against the SHA-256 sums recorded here and in
`fetched/*.sha256`. Anything that differs is refused.

### Cyberduck 9.7.0 (46636) — NIBArchive, 18 nibs

- Archive: https://update.cyberduck.io/release/Cyberduck-9.7.0.46636.zip,
  SHA-256 d5b96898ebf50c742168805825f865c89b890bb3195dcec7e38c9e5538b3341d.
- Files: the 8 nibs in `Cyberduck.app/Contents/Resources` and the 10 in
  its `en.lproj` (`fetched/cyberduck-9.7.0.sha256`); the other 35
  localizations are not used.
- Sources: https://github.com/iterate-ch/cyberduck tag `release-9-7-0`,
  commit dc03891393eb93e56bb63743beb3d53f24a9d6b8:
  `osx/src/main/resources/*.xib` and
  `i18n/src/main/resources/en.lproj/*.xib`.
- Licence: GPL-3.0 (the repository's `LICENSE.txt`).

### VLC 3.0.24 (intel64) — keyed archives, 27 nibs

- Archive:
  https://download.videolan.org/pub/videolan/vlc/3.0.24/macosx/vlc-3.0.24-intel64.dmg,
  SHA-256 1ef6c903e2dc026d4e58ddf7b2a9ed0eb6f8caf80a9a9f46f96490340b962707
  (the same as VideoLAN's published `.sha256`).
- Files: the 27 nibs of `VLC.app/Contents/Resources/English.lproj`
  (`fetched/vlc-3.0.24.sha256`).
- Sources: https://github.com/videolan/vlc (VideoLAN's mirror) tag
  `3.0.24`, commit 6de05adcbaf2e8b85fe86aad4169393098628119:
  `modules/gui/macosx/UI/*.xib`.
- Licence: GPL-2.0-or-later (the tree's `COPYING`; the files of
  `modules/gui/macosx` carry GPL notices).

## Checked

Each of the 52 nibs was paired with its `.xib`, and its buttons, text
fields and menu items counted against the source's; every difference is
explained in docs/NIBS.md §5. Every NIBArchive nib passes
`tools/nibprobe.py`'s checks.

Decoded by Quasar (APPKIT.md A9c5, NIBS.md §14), the 19 nibs that decode
were compared with their `.xib` sources' objects (`tools/xibobjects.py`,
`compare.sh`): 18 the same, one with an explained difference.
