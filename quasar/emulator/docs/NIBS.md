# Compiled interface files (nibs): Quasar's notes on the format

Status: notes of APPKIT.md A9a (2026-12-28), written from the studied
files listed in `tests/appkit/nibs/SOURCES.md`, as owner decision AO-3
and APPKIT.md AD-11 require. Since A9b, `support/nib.nc` reads both
containers into one graph (§7) with every check below; nothing in AppKit
uses it yet (A9c–A9d).

How these notes were made. Every statement below was checked against
the 52 studied files with `tools/nibprobe.py`, which parses them under
the stated reading and reports every check that fails. The starting
guesses for the binary format's tables were general knowledge, not a
document read for this work; no description of the format, no other
implementation of nib loading (GNUstep, Cocotron, Darling and the like),
no Apple code and no Xcode or `ibtool` binary was read. Where a note says
"seen", it is what the files show and nothing more: a reader must refuse
what was not seen, not guess it (AD-11).

## 1. Where nibs are

- A file `NAME.nib` in a bundle's `Resources` or in a localization's
  `Resources/LANG.lproj` (VLC uses `English.lproj`, Cyberduck and Sparkle
  `en.lproj`; Cyberduck also keeps unlocalized ones in `Resources`).
- A directory `NAME.nib/` holding one file per minimum macOS version,
  `keyedobjects-101300.nib` and `keyedobjects-110000.nib` in Sparkle
  2.9.4: the six digits read as a version (10.13.00, 11.00.00). The two
  files differ only in what depends on the system (the older one has
  `NSTableViewStyle` and other column widths). Which one macOS loads is
  not documented. Quasar's rule (`nib.choose`): the
  `keyedobjects-NNNNNN.nib` with the highest version not above the one
  Quasar reports (11.6, FOUNDATION.md), else a plain `keyedobjects.nib`;
  neither is a failure to load.
- `Info.plist`'s `NSMainNibFile` names a nib without its extension
  (VLC: `MainMenu`).

## 2. Two containers

A nib is one of two containers holding the same object graph:

| First bytes | Container | Seen in |
|---|---|---|
| `bplist00` | a binary property list written by `NSKeyedArchiver` (`$archiver` "NSKeyedArchiver", `$version` 100000), read as Foundation reads keyed archives (FOUNDATION.md F4d) | VLC 3.0.24, Sparkle 1.16.0, Breakpad 0.1.3 (32 files) |
| `NIBArchive` | the binary format of §3 | Cyberduck 9.7.0, Sparkle 2.9.4 (20 files) |

In both, the top-level object has two keys: `IB.objectdata`, an
`NSIBObjectData` (§4), and `IB.systemFontUpdateVersion`, an integer.

## 3. The `NIBArchive` container

All integers little-endian.

**Header**, 50 bytes: the 10 bytes `NIBArchive`; two 32-bit numbers,
1 and 10 in every studied file (Quasar refuses others); then four pairs
of 32-bit numbers, a count and a file offset, for the tables in this
order: objects, keys, values, classes. In every studied file the objects
start at 50, each table ends exactly where the next begins, and the
classes end at the end of the file. A reader checks all of that.

**Variable-length numbers** ("varint" below): 7 bits per byte, lowest
group first; the byte with its high bit **set** is the last.

**Objects**: per object three varints: its class (an index into the
classes), the index of its first value, and its number of values. The
values of an object are that run of the value table. In 18 files the
runs follow object order; in Sparkle 2.9.4's two they do not, but in all
20 the runs cover every value exactly once. A reader must not assume the
order; it checks that runs are inside the table.

**Keys**: per key a varint length and that many bytes of UTF-8, no
terminator.

**Values**: per value a varint key index, a type byte, and the data:

| Type | Data | Seen as |
|---|---|---|
| 0 | 1 byte | small integers (0 to 127 seen) |
| 1 | 2 bytes | integers 128 to 28934 seen |
| 2 | 4 bytes | integers up to 2^31 − 1 |
| 3 | 8 bytes | larger integers and every negative one (writing direction −1, selected index −1) |
| 4 | none | false |
| 5 | none | true |
| 6 | 4-byte float | stack view spacing, hugging, insets |
| 7 | 8-byte double | font sizes, constraint constants, slider limits |
| 8 | varint length, bytes | data (`NS.bytes` of strings, below) |
| 9 | none | nil |
| 10 | 4-byte object index | a reference to another object |

The integers read as two's-complement signed values stored in the
smallest of the four widths that holds them (no 1-byte value above 127,
no 2-byte value below 128, no 4-byte value at or above 2^31). Any other
type byte is refused.

**Classes**: per class a varint name length (the terminating NUL
included), a varint count of extra 32-bit numbers, those numbers, and
the name. The count was 0 in every studied class entry; Quasar refuses
entries with extras until a file shows what they mean.

**Inside objects** (seen): strings are `NSString` or `NSMutableString`
with one data value `NS.bytes` (UTF-8); numbers are `NSNumber` with
`NS.intval`, `NS.boolval` or `NS.dblval`; arrays, sets and dictionaries
(`NSArray`, `NSMutableArray`, `NSMutableSet`, `NSDictionary`,
`NSMutableDictionary`) have `NSInlinedValue` (true) and one value under
the key `UINibEncoderEmptyKey` per element, in order; a dictionary's
alternate key, value (seen in A9b: Cyberduck's attribute dictionaries
read `"NSColor"`, an `NSColor`, `"NSFont"`, an `NSFont`, and every key
is a string). No other class has those keys. `NSValue` holds sizes
as `NS.special` and `NS.sizeval`. An object can be referenced from many
places and references form cycles (a view's `NSSuperview` and its
`NSSubviews`); a reader keeps each object once.

## 4. The object graph (both containers)

`NSIBObjectData` has, in all 52 files of both kinds: `NSRoot` (the
File's Owner placeholder, an `NSCustomObject`), `NSVisibleWindows` (a
set), `NSConnections` (an array of connectors), `NSObjectsKeys` and
`NSObjectsValues` (the parent of each object, as two parallel arrays),
`NSOidsKeys` and `NSOidsValues` (Interface Builder's object numbers),
and `NSAccessibilityConnectors`, `NSAccessibilityOidsKeys` and
`NSAccessibilityOidsValues`.

Objects seen that are not AppKit's ordinary classes:

- `NSCustomObject`: a placeholder or an object to create, by
  `NSClassName` (File's Owner, First Responder, the application,
  objects of the application's own classes).
- `NSClassSwapper`: an object whose class in the `.xib` is a custom one
  (`customClass`), with `NSClassName` (the custom class) and
  `NSOriginalClassName` (the AppKit class), and the original class's
  own keys beside them. Breakpad's two `LengthLimitingTextField`s are
  stored this way, which is why the nib has 6 `NSTextField`s and the
  `.xib` 8 text fields.
- `NSWindowTemplate`: a window to create, with `NSWindowRect`,
  `NSWindowStyleMask`, `NSWindowTitle`, `NSWindowClass`, `NSWindowView`
  (its content view), `NSMinSize`, `NSMaxSize`, `NSFrameAutosaveName`
  and others.
- Connectors: `NSNibOutletConnector` and `NSNibControlConnector`
  (`NSSource`, `NSDestination`, `NSLabel`: the outlet's name or the
  action's selector). An action without `NSDestination` (91 of 129 in
  Cyberduck) goes to the First Responder. `NSNibBindingConnector`
  (Cocoa bindings) and `NSIBUserDefinedRuntimeAttributesConnector` are
  seen too.
- `NSCustomResource`: a named image or other resource of the bundle or
  the system (`NSClassName`, `NSResourceName`, `IBNamespaceID`, and in
  Cyberduck's sometimes `NSCatalogName`).

## 5. Comparing with the `.xib` source

Element counts match each nib's `.xib` (for example Cyberduck's
`Navigation`: 2 segmented controls, 1 pop-up button, 1 menu item, 8
constraints). Buttons, text fields and menu items were counted in all 52
pairs; where they differ, the difference is §4's class swappers (11
files), or in VLC's `LogMessageWindow` two menu items the `.xib` does not
declare: the separators the compiler adds as the menu form
(`NSToolbarItemMenuFormRepresentation`) of a toolbar's space and flexible
space items. Frames do not always:
`Navigation.xib` gives a segmented control `x="381" width="56"` and the
nib's `NSFrame` is `{{384, 6}, {50, 24}}`, so the compiled frame is the
control's frame, not the alignment rectangle the `.xib` stores. A9e's
comparisons check positions within each control's alignment insets.

## 6. Counts

| | Files | Objects | Classes (distinct) |
|---|---|---|---|
| NIBArchive (Cyberduck 18, Sparkle 2.9.4 2) | 20 | 8,900 | 82 |
| Keyed archive (VLC 27, Sparkle 1.16.0 4, Breakpad 1) | 32 | 23,995 entries of `$objects` | 86 |

The class lists are A9c's starting work list: each is decoded as the
studied files encode it, or reported by name.

## 7. Quasar's graph (A9b)

`support/nib.nc` reads either container (by its first bytes) into one
graph, in the keyed archive's model that Foundation already decodes:

- objects with a class name and their fields in the file's order; a
  field's value is nil, a boolean, a 64-bit integer, a real (marked when
  it was a 32-bit float), data, a UTF-8 string, a reference to an object,
  or a list of such values;
- strings and numbers are values: NIBArchive's `NSString` and
  `NSNumber` objects are folded into the places that refer to them (an
  `NSString` must be one `NS.bytes` of UTF-8, an `NSNumber` one
  `NS.intval`, `NS.dblval` or `NS.boolval` of a fitting type), as a keyed
  archive stores them; an `NSMutableString` stays an object, with its
  text as `NS.string` as in a keyed archive;
- collections have `NS.objects` (and dictionaries `NS.keys`) as lists,
  from NIBArchive's elements or the keyed archive's arrays; a collection
  must have exactly one `NSInlinedValue`, true, and no other field, a
  dictionary an even number of elements;
- the root is NIBArchive's object 0, or for a keyed archive an
  `NSObject` made from `$top`.

Keyed archives are read with `support/plist.nc` and checked too:
`$archiver` NSKeyedArchiver, `$version` 100000, `$null` first, every
`$class` a reference to a description with a `$classname`, every
reference inside `$objects`, no reference to a class description as a
value, no integer above the signed 64-bit range, lists one level deep,
no dates or dictionaries as values.

`write_nibarchive` writes a graph back as a NIBArchive file; reading it
gives the same graph. `tests/validate/nibcheck.nc` uses that for its
round trip, and can dump a graph (objects numbered from the root, fields
sorted by key) and summarize it. On the 52 studied files: every one
reads and survives the round trip; the classes of each graph match an
independent reading of the same file (the probe for NIBArchive, Python's
`plistlib` for keyed archives), and the 49 windows' titles match their
`.xib` (a window with no `title` there has an empty one).

## 8. Decoding (APPKIT.md A9c, AD-13)

`cocoa/nibcoder.nc` decodes the graph's objects with a coder,
`_QuasarNibDecoder` (an `NSCoder`, keyed): each class's `-initWithCoder:`
asks for its keys, as on macOS, so a program's classes in a nib decode
themselves. What the nib's own entries become (A9c1):

| Entry | Becomes |
|---|---|
| the root (`NSObject`: `IB.objectdata`) | where decoding starts; `IB.systemFontUpdateVersion` is read and not applied |
| `NSIBObjectData` | Quasar's record of the nib: `NSRoot`, `NSObjectsKeys` and `NSObjectsValues` (the objects and their parents; File's Owner is `NSNull` there when there is no owner), `NSConnections`, `NSVisibleWindows`; the accessibility and object-id keys are read and not applied |
| `NSCustomObject` | `NSRoot`'s entry: the owner the nib is loaded for (File's Owner); the class name `NSApplication`: the shared application (in every studied `.xib` it is the Application placeholder, id -3, which the `.xib` gives the class `NSObject`); any other class: `+alloc`, `-init` |
| `NSClassSwapper` | an object of `NSClassName`, a subclass of `NSOriginalClassName`, decoded by `-initWithCoder:` from the original class's keys |
| `NSNibOutletConnector`, `NSNibControlConnector`, `NSNibConnector`, `NSNibBindingConnector`, `NSIBUserDefinedRuntimeAttributesConnector`, `NSIBHelpConnector` | Quasar's records of the connections (source, destination, label; binding, key path, options; key paths and values; file and marker), connected by A9d |
| `NSArray`, `NSSet`, `NSDictionary` and their mutable forms | the collections, from their elements |
| `NSMutableString`, `NSNull` | themselves |

First Responder is not in the compiled nib: an action whose
`NSDestination` is absent goes to the responder chain (A9d).

The key check: when an object's `-initWithCoder:` returns, each key of
its entry must have been asked for or be listed below for its class or a
superclass; any other key, and a class Quasar does not have, is logged
(`quasar: error: nib: ...`) and fails the whole decoding. Keys read and
not applied:

| Class | Keys | Why |
|---|---|---|
| `NSCustomObject`, `NSClassSwapper` | `IBClassReference` | Interface Builder's record of the class's module |
| `NSIBObjectData` | `NSAccessibilityConnectors`, `NSAccessibilityOidsKeys`, `NSAccessibilityOidsValues` | accessibility (left out, APPKIT.md §2) |
| `NSIBObjectData` | `NSOidsKeys`, `NSOidsValues` | Interface Builder's numbering of the objects |
| `NSNibOutletConnector` | `NSChildControllerCreationSelectorName` | storyboard segues (nil in every studied nib) |
| `NSNibBindingConnector` | `NSNibBindingConnectorVersion` | the version of the connector's encoding |
| the root | `IB.systemFontUpdateVersion` | the system font's version |

Values: strings, numbers (32-bit floats as the double they convert to),
data and collections are values; asking for a key with a type it does
not have (a boolean that is a string, an int that does not fit, bytes
that are a number, an object of a class other than the one asked for)
fails the decoding. Frames and other geometry are strings
(`"{{x, y}, {w, h}}"`), read with `decodeRectForKey:` and its siblings,
which every `NSCoder` has (FOUNDATION.md F4d).


## 9. Views, colours, fonts and images (APPKIT.md A9c2)

`cocoa/nibviews.nc` gives `NSView`, `NSColor` and `NSFont` an
`-initWithCoder:`, and the coder two entries of its own. The keys and
their meaning were learned from the studied nibs, each value set against
its `.xib` source (§5); counts are over the 51 nibs that have one.

| Entry | Becomes |
|---|---|
| `NSView` (and its subclasses, through `[super initWithCoder:]`) | a view of the entry's class, its frame from `NSFrame`, or `NSFrameSize` at the origin; `-initWithFrame:` is not sent (Apple's documentation for decoded views) |
| `NSCustomView` | an object of `NSClassName`, which must be a view class, made with `+alloc` and `-initWithFrame:` with the entry's frame, then given the view keys below |
| `NSColor` | `NSColorSpace` 6, a catalog colour: for `NSCatalogName` "System", the system colour named `NSColorName`; a name Quasar does not have gives the entry's `NSColor`, the colour Interface Builder stores alongside. 1, calibrated RGB: `NSRGB` "r g b" or "r g b a" (bytes, numbers in text). 3, calibrated white: `NSWhite` "w" or "w a". |
| `NSFont` | `+fontWithName:size:` from `NSName` and `NSSize` (names such as `.AppleSystemUIFont` map as in AD-6); a font Quasar cannot find gives the system font at that size, with a warning |
| `NSCustomResource` | for `NSClassName` "NSImage", `+imageNamed:` with `NSResourceName`, and `NSImageIsTemplate`; an image the application does not have is nil, with a warning |

`NSvFlags`, a 32-bit word stored signed:

| Bits | Meaning | Evidence |
|---|---|---|
| 0–5 | the autoresizing mask (`NSViewWidthSizable` 2 and the rest, as documented) | the `.xib`'s `autoresizingMask`; where the `.xib` has none (Auto Layout) the nib holds the default 12 |
| 0x100 | `autoresizesSubviews` | absent exactly where the `.xib` says `autoresizesSubviews="NO"` |
| 12–13 | the focus ring type (1: none, 2: exterior) | 0x1000 exactly where the `.xib` says `focusRingType="none"` |
| 0x80000000 | hidden | the `.xib`'s `hidden="YES"` |

All 1,790 `NSvFlags` in the material (31 classes) use only these bits;
any other bit fails the decoding with "NSvFlags has bits Quasar does not
read".

The other view keys: `NSSubviews` (added in order; an element that is
not a view fails), `NSNextKeyView`, `NSViewConstraints` (added; the
constraints decode in A9c4), `NSDoNotTranslateAutoresizingMask`
(`translatesAutoresizingMaskIntoConstraints` NO), `NSHuggingPriority`
and `NSAntiCompressionPriority` ("{horizontal, vertical}", the content
hugging and compression resistance priorities), `IBNSClipsToBounds`,
`NSViewIsLayerTreeHost` (`wantsLayer`), `NSReuseIdentifierKey` (the
identifier). `NSSuperview` and `NSNextResponder` are the container,
which adds the view through its own `NSSubviews`; they are read and not
applied.

Read and not applied:

| Class | Keys | Why |
|---|---|---|
| `NSView` | `NSNibTouchBar` | the Touch Bar (left out, §2) |
| `NSView` | `IBNSLayoutMarginsGuide`, `IBNSSafeAreaLayoutGuide` | Interface Builder's layout guides, not in Quasar's Auto Layout (A7c) |
| `NSView` | `NSViewWantsBestResolutionOpenGLSurface` | OpenGL surfaces (left out) |
| `NSCustomView` | `IBClassReference` | as for custom objects (§8) |
| `NSColor` | `NSComponents`, `NSCustomColorSpace`, `NSLinearExposure` | the components again in the colour's own space, its ICC profile, its exposure; the calibrated components are used |
| `NSFont` | `NSfFlags`, `NSHasWidth`, `NSTextStyleDescriptor` | flags whose meaning the `.xib` does not show; the font is chosen by name and size |
| `NSCustomResource` | `IBDesignSize`, `IBDesignImageConfiguration`, `IBNamespaceID`, `NSCatalogName` | Interface Builder's preview of the image |

In the material: colour spaces 6 (214), 3 (154) and 1 (14), no other;
every catalog colour is in "System" and has its fallback; of the 24
names, 18 are Quasar's system colours and 6 (`headerColor`,
`_sourceListBackgroundColor`, `textInsertionPointColor`,
`controlDarkShadowColor`, `controlShadowColor`, `windowFrameColor`, 9
uses) take the fallback. 211 fonts. 126 resources, all images. A colour
in another space, a catalog colour with neither, and a resource that is
not an image fail.
