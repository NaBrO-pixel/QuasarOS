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

## 10. Cells and controls (APPKIT.md A9c2b)

`cocoa/nibcontrols.nc`. A control decodes as a view (§9), set up first
by its Quasar class's own setup (its `-initWithFrame:`, called as a
function: decoding does not send `-initWithFrame:`, so a program's
override is not run), then reads its own keys, superclasses first. Cells
are set up the same way (their class's `-init`). Learned from 673 cells
paired with their `.xib` elements (the control's frame finds the
element, its `key="cell"` child the cell) and the 1,127 cells with a
control in the whole material.

**Where a control and its cell disagree, the cell is right.** 48 cells
are disabled (`.xib` `enabled="NO"`) whose controls say `NSEnabled` true;
the cell's alignment matches the `.xib` in all 673, the control's
`NSControlTextAlignment` in 637: it has the `NSTextAlignment` values of
the machine that built the nib, where right and centre are swapped
(macOS gives them the iOS values on arm64). So the control's copies
(`NSEnabled`, `NSControlTextAlignment`, `NSControlSize`,
`NSControlLineBreakMode`, `NSControlUsesSingleLineMode`,
`NSControlRefusesFirstResponder`) are read and not applied; the control
applies `NSCell`, `NSControlContinuous` and `NSTag`.

`NSCellFlags` (32 bits, stored signed):

| Bit | Meaning | Evidence (`.xib`) | Applied |
|---|---|---|---|
| 0, 21 | selectable | `selectable="YES"`, both exactly | `setSelectable:` |
| 20 | scrollable | `scrollable="YES"`, exactly | no setting in Quasar |
| 22 | bezeled | text fields' `borderStyle="bezel"`, pop-ups' `borderAndBezel` | `setBezeled:` |
| 28 | editable | `editable="YES"`, exactly | `setEditable:` |
| 29 | disabled | `enabled="NO"`, exactly | `setEnabled:` |
| 31 | state on | `state="on"`, exactly | `setState:` |
| 6 | a line break mode is given | set exactly where the `.xib` has `lineBreakMode` | no (bits 9–11 of the second word) |
| 26 | clear only in image cells and some slider and stepper cells | the cell type, not shown by the `.xib` | no |
| 8, 18, 19 | the actions sent: dragged (sliders), mouse down (sliders, steppers), periodically (continuous buttons, steppers, text fields) | the control's `NSControlSendActionMask` | no (`NSControlContinuous`) |
| 5, 23 | set in every stepper and action cell (5); segmented and table header cells (23) | not shown | no |

`NSCellFlags2`:

| Bit | Meaning | Evidence | Applied |
|---|---|---|---|
| 6 | single line mode | `usesSingleLineMode="YES"`, exactly | no setting |
| 8 | truncates the last visible line | `truncatesLastVisibleLine` | no setting |
| 9–11 | the line break mode (0 word wrap … 5 truncating middle) | `lineBreakMode`, 1,127 of 1,127 with the control's `NSControlLineBreakMode` | no setting (Quasar's cells have none) |
| 12 | allowsUndo NO | `allowsUndo="NO"`, exactly | no setting |
| 17–18 | control size: 1 small, 2 mini | `controlSize`, exactly | `setControlSize:` |
| 22 | sendsActionOnEndEditing | exactly | text field cells |
| 25 | refusesFirstResponder | exactly | `setRefusesFirstResponder:` |
| 26–28 | alignment: 0 left, 1 right, 2 centre, 3 justified, 4 natural (Quasar's `NSTextAlignment` values) | `alignment`, 673 of 673 | `setAlignment:` |
| 30 | allowsEditingTextAttributes | exactly | no setting |
| 13, 15, 31 | action cells (13), 13 text field cells (15), one text field cell (31) | not shown | no |

`NSButtonFlags` (button cells; pop-up cells in A9c3):

| Bits | Meaning | Evidence | Applied |
|---|---|---|---|
| 19–22 | the image position: 0 none, 1 above, 5 right, 7 left, 8 only, 9 overlaps | `imagePosition`, exactly | `setImagePosition:` |
| 23 | bordered | `borderStyle="border"` or `borderAndBezel`, exactly | `setBordered:` |
| 25–31 | highlight and state masks: 31 pushIn, 30 changeContents, 28–29 changeGray and changeBackground, 27 lightByContents, 25–26 lightByGray and lightByBackground (each pair always together in the material, so which bit is which is not shown) | the `<behavior>` element, exactly | no (`NSAuxButtonType`, the type, gives them) |
| 14 | inset 2 | `inset="2"` | no setting |
| 15 | transparent | `transparent="YES"` (one button) | no setting (planned) |
| 8, 12 | set exactly where the alternate image is an `NSButtonImageSource` | | no |
| 18 | three check boxes | not shown | no |
| 17 | set exactly where `NSAlternateImage` holds an `NSFont` instead of an image: the three Quit push buttons of Platypus 5.3's `ScriptExec` `MainMenu.nib` (REAL_APPLICATIONS.md R4c; `0x86824000`, where the material's other rounded push buttons are `0x86804000`) | not in their `.xib` | the font is read and not applied (the cell's font is `NSSupport`); the bit without such a font fails |

`NSButtonFlags2`: the bezel style is `(f & 7) | ((f & 0x20) >> 2)`
(all eleven styles in the material, matching `NSBezelStyle` where both
are present; a disagreement fails); bits 6–7 the image scaling (2
proportionally down, 1 up or down, 3 axes independently; no setting on
buttons); bit 3 is set in recessed cells only (not shown, not applied).
`NSAuxButtonType` is the `NSButtonType`, applied first (`-setButtonType:`
sets a check box's alignment, which the flags then give).

Other cell keys: `NSContents` (a button's title, other cells' string, or
an image; since A13b a text field cell's value may be a number, as VLC's
`Open` and `SimplePreferences` archive beside their formatters; anything
else fails), `NSSupport` (the font), `NSTag`, `NSAction` (a selector's
name), `NSTarget`; for buttons `NSAlternateContents`, `NSKeyEquivalent`,
`NSNormalImage`; `NSAlternateImage` and the `NSButtonImageSource` of
check boxes and radio buttons (`NSSwitch`, `NSRadioButton`: the type's
own image, which Quasar draws) are read and not applied; for text field
cells `NSTextColor`, `NSBackgroundColor`, `NSDrawsBackground`,
`NSPlaceholderString`, `NSTextBezelStyle`, `NSFormatter` (the cell's
formatter since A13b; not a formatter: it fails). Read and not applied:
`NSControlView` (the control sets itself), `NSPeriodicDelay`,
`NSPeriodicInterval`, `NSBezelTintColor`, `NSCellIdentifier`,
`NSAccessibilityOverriddenAttributes`, `NSControlBorderShape`, `NSAllowedInputLocales`,
`NSCharacterPickerEnabled`.

**Slider, stepper and segmented cells; cells their controls read.**
Since A13c `NSSliderCell`, `NSStepperCell` and `NSSegmentedCell` are
objects (FRAMEWORKS.md §7e), decoded by `NSCell`'s `-initWithCoder:`
with the keys below and taken by their control as `NSControl` takes its
cell; an application's subclass of them is stood in (§17), and a
slider, stepper or segmented control whose cell is of another class
fails ("an NSSlider whose cell is not an NSSliderCell"). `NSImageView`
keeps its state itself (A6b; no `NSImageCell`) and reads its cell's
entry (§8: such an entry becomes no object; a second reference to it, or
a program's subclass of it, fails). The keys: the cell's flags (enabled,
size, refusesFirstResponder; the state, editable, selectable, bezeled and
alignment bits are not applied to these cells, as before A13c), font and
tag; sliders `NSMinValue`, `NSMaxValue`,
`NSValue`, `NSAltIncValue`, `NSNumberOfTickMarks`,
`NSAllowsTickMarkValuesOnly`, `NSVertical` (`NSTickMarkPosition`: no
setting); steppers `NSMinValue`, `NSMaxValue`, `NSIncrement`, `NSValue`,
`NSValueWraps`, `NSAutorepeat` (the control's `NSStepper*` copies are 0
in all 41 and not applied); segmented controls `NSSegmentStyle`,
`NSTrackingMode`, `NSSelectedSegment` and the `NSSegmentItem` entries of
`NSSegmentImages` (label, image, width, tag, selected); image views
`NSAlign`, `NSScale`, `NSStyle` (the documented `NSImageAlignment`,
`NSImageScaling`, `NSImageFrameStyle` values), the image, and the
control's `NSEditable` and `NSDragTypes`.

`NSSearchFieldCell` (A12c; five in the material, Cyberduck's
`Transfer`, `Browser` and `Profiles`, VLC's `MainWindow` and
`LogMessageWindow`): a text field cell's keys and `NSSearchButtonCell`,
`NSCancelButtonCell` (each an `NSButtonCell` whose `NSTarget` is the
search field cell and whose `NSAction` is `_searchFieldSearch:` or
`_searchFieldCancel:`, as in all five; another class, target or action
fails), `NSMaximumRecents`, `NSSearchFieldFlags` (4 bytes, `06 00 00 00`
in all five; Apple documents no meaning for them, so other bytes fail);
`NSAutomaticTextCompletionStored` and `NSAutomaticTextCompletionDisabled`
are read and not applied (Quasar's fields complete nothing).
`NSSearchField` is a text field's keys.

`NSMatrix` (A12d; seven in VLC's `Open`, `ConvertAndSave`,
`SimplePreferences` and `StreamOutput`): the control's keys, then
`NSMatrixFlags`, `NSCellClass` (a class name: a cell class Quasar has),
`NSProtoCell` (a cell, or nil), `NSNumRows`, `NSNumCols`, `NSCells`
(exactly rows × columns cells, row by row), `NSCellSize`,
`NSIntercellSpacing`, `NSBackgroundColor`, `NSCellBackgroundColor`,
`NSSelectedRow`, `NSSelectedCol`; `NSCellIsDiscardable` is read and not
applied. All seven are radio matrices with `allowsEmptySelection="NO"`
in their `.xib`; their `NSMatrixFlags` are 0x44000000, with 0x00800000
where the `.xib` keeps `autosizesCells` (YES by default: the three that
do not set it NO). Quasar reads those two values as that (radio mode, no
empty selection, autosizing by the bit); others fail, as Apple documents
no bits. All seven archive -1 as the selected row and column with one
cell on (`NSCellFlags` with the state bit); Quasar takes that cell as the
selected one. The matrix's own `NSCell` (an `NSActionCell`) is its cell,
which holds its target and action.

`NSTokenField` (A12d; Cyberduck's `Host`, and `Bookmark`'s class
swapper): a text field's keys, then `NSTokenFieldVersion` (2, Host's;
others fail) and `NSDragTypes` (registered); the cell must be an
`NSTokenFieldCell` (Bookmark's swapper turns a text field whose cell is
an `NSTextFieldCell` into a token field, which Apple's documentation
does not describe: it fails by name). `NSTokenFieldCell`: a text field
cell's keys, `NSTokenStyle` (0 to 4, else it fails), `NSCompletionDelay`,
`NS.representedObjects` (an array: the tokens; else it fails);
`NSAutomaticTextCompletionDisabled` and `...Stored` are read and not
applied. Host's cell is not editable (its `.xib` does not make it so).

`NSBox`: `NSBoxType`, `NSTitlePosition`, `NSTitleCell` (its string and
font), `NSContentView`, `NSOffsets` (the margins), `NSTransparent`;
`NSBorderType` is read and not applied (Quasar's boxes have no border
type). `NSProgressIndicator`: `NSpiFlags` (bit 1 indeterminate, 12
spinning style, 13 not displayed when stopped, 8 small; 0 bezeled, 2 and
14 always set, 3 in two: not applied), `NSMinValue`, `NSMaxValue`,
`NSProgressIndicatorDoubleValue`.

Foundation's values: `NSNumberFormatter` from `NS.attributes` (the
properties by name, through key-value coding). `formatterBehavior` says
which behaviour the formatter has: Apple's documentation names
`NSNumberFormatterBehavior10_0` (before macOS 10.4) and `Behavior10_4`
without their numbers, and the material's `.xib` sources show them
(`formatterBehavior="10_0"` archived as 1000, in 10 formatters;
`custom10_4` and `default10_4` as 1040, in 18). Quasar's formatter has the
10.4 behaviour: 1040 is applied; 1000 fails ("a formatter of the 10.0
behaviour"), as do another value and a formatter without the key (all
28 in the material have it). A9 to A12 took 1000 for the 10.4 behaviour
and refused 1040 under the 10.0 name; A13a corrected it (APPKIT.md
AD-16). `attributedStringForZero`,
`formatWidth`, `generatesDecimalNumbers`, `paddingPosition`,
`roundingIncrement` are read and not applied; any other name fails); the
`NS.*` keys beside it repeat the settings in the 10.0 form and are not
applied; `NS.rounding` (`NSDecimalNumberHandler`) is read by the
formatter. `NSDecimalNumberPlaceholder` becomes an `NSNumber` of its
value (mantissa × 10^exponent; Quasar has no `NSDecimalNumber`).
`NSAttributedString`, `NSLocale` (`NS.identifier`), `NSParagraphStyle`
(alignment, line break mode; tab stops fail).

`NSImage` objects (four in VLC's nibs): `NSSize` and `NSReps`, pairs of
a kind and an `NSBitmapImageRep` whose `NSTIFFRepresentation` is read by
a baseline TIFF reader written from the TIFF 6.0 specification:
uncompressed, 8 bits a sample, chunky, grey or RGB with or without alpha,
in strips; anything else fails by name. The material's four are 1×1
transparent grey images. `NSColor`, `NSImageFlags` and `NSResizingMode`
are read and not applied.

## 11. Windows, menus, pop-up buttons, tab views (APPKIT.md A9c3)

`cocoa/nibwindows.nc`. Learned from the 42 window templates, 166 menus,
559 menu items, 100 pop-up buttons and 11 tab views of the material; the
window flags from the 36 templates paired with their `.xib` `<window>`
elements by content rectangle.

**Windows.** An `NSWindowTemplate` entry becomes the window itself, of
the class `NSWindowClass` names (`NSWindow`, `NSPanel`, or a program's
subclass, which must exist and descend from `NSWindow`), set up by
Quasar's `-initWithContentRect:styleMask:backing:defer:` called as a
function, as views are (§9): a program's override is not run (which
initializer macOS uses here is not documented). Applied: `NSWindowRect`
(the content rectangle, in screen coordinates), `NSWindowStyleMask` (the
bits Quasar's SDK declares; others fail), `NSWindowTitle`,
`NSWindowView` (the content view), `NSMinSize`, `NSMaxSize` (the frame's),
`NSWindowCollectionBehavior`, `NSUserInterfaceItemIdentifier`,
`NSFrameAutosaveName` (A8b's autosave, which may move the window).
`NSWindowBacking` must be 2 (buffered, all 42). `NSWTFlags`:

| Bit | Meaning | Evidence (`.xib`) | Applied |
|---|---|---|---|
| 12 | hasShadow NO | one window, the only one with `hasShadow="NO"` | `setHasShadow:` |
| 19–22 | the initial position struts | `windowPositionMask` (`topStrut` bits 19 and 21, `rightStrut` 20 and 22, exactly; left and bottom are in nearly every window and not separable) | no: the window is placed at `NSWindowRect` |
| 29 | set in all 42 | not shown | no |
| 30 | releasedWhenClosed NO | exactly | `setReleasedWhenClosed:` |
| 31 | hidesOnDeactivate | exactly | no (no setting in Quasar) |

Read and not applied: `NSWindowContentMinSize`, `NSWindowContentMaxSize`
(the content's sizes beside the frame's), `NSScreenRect` (the building
machine's screen), `NSWindowIsRestorable` (Quasar has no state
restoration), `NSWindowAnimationBehavior`, `NSTitlebarAppearsTransparent`,
`NSContentBorderThicknessMinY`,
`NSAutorecalculatesContentBorderThicknessMinY`, `NSMinFullScreenContentSize`
and `NSMaxFullScreenContentSize` (`{0, 0}` in all), `IBClassReference`
(Interface Builder's record of the class). `NSWindowSubtitle` must be
empty (all 9). `NSViewClass` holds a window's toolbar (one template);
Quasar has no `NSToolbar` and refuses it. Whether a window is visible at
launch is the nib's `NSVisibleWindows` (A9d).

**Menus.** `NSMenu`: `NSTitle`, `NSMenuItems`, `NSNoAutoenable`, and
`NSName` (`_NSMainMenu`, `_NSAppleMenu`, `_NSServicesMenu`,
`_NSWindowsMenu`, `_NSRecentDocumentsMenu`), kept with the menu for nib
loading (A9d). `NSMenuItem`: `NSTitle`, `NSIsSeparator`, `NSKeyEquiv`,
`NSKeyEquivModMask` (shift, control, option and command; an item
without it has no modifiers, as the `.xib`'s empty
`keyEquivalentModifierMask` shows for the four such items with a key
equivalent), `NSState`, `NSTag`, `NSIsDisabled`, `NSImage`, `NSSubmenu`,
`NSAction`, `NSTarget`. Two targets are Quasar's own business and are not
applied: `submenuAction:` to the item's own submenu (all 57: Quasar's
menus open submenus themselves) and `_popUpItemAction:` to the pop-up's
cell (165: Quasar's pop-ups select the item themselves). `NSMnemonicLoc`
must be `NSNotFound` (0x7fffffff, all 559). Read and not applied:
`NSAttributedTitle` (5; the plain title beside it is applied),
`NSOnImage` and `NSMixedImage` (the system's `NSMenuCheckmark` and
`NSMenuMixedState` in all 559; Quasar draws its own), `NSIsAlternate`,
`NSHiddenInRepresentation`, `NSAllowsKeyEquivalentLocalization`,
`NSAllowsKeyEquivalentMirroring`; `NSMenu` (the menu holding the item,
which adds it).

**Pop-up buttons.** Quasar's `NSPopUpButton` keeps its state in the
button, so its `NSPopUpButtonCell` is an entry the button reads (§8): the
cell flags (enabled, size, refusesFirstResponder), font and tag as for
other such cells (§10); `NSButtonFlags` and `NSButtonFlags2` checked
against the bits §10 knows; `NSPullDown`, `NSMenu`, and the selection:
`NSMenuItem` (which must be an item of the menu) or else
`NSSelectedIndex` (-1: none); where both are given they must agree. Read
and not applied: `NSContents` (the selected item's title),
`NSAlternateContents`, `NSKeyEquivalent`, `NSAuxButtonType`,
`NSBezelStyle`, `NSPeriodicDelay`, `NSPeriodicInterval`, `NSAltersState`,
`NSUsesItemFromMenu`, `NSMenuItemRespectAlignment`, `NSArrowPosition` (1
centre, 2 bottom), `NSPreferredEdge` (1 or 3). Seven pop-ups use a
program's cell subclass (VLC's `VLCHUDPopUpButtonCell`), which Quasar
refuses by name.

**Tab views.** `NSTvFlags` is the `NSTabViewType` in the material: 0
(tabs on top, 4) or 6 (`noTabsNoBorder`, 7); other values fail.
`NSDrawsBackground` is absent where the `.xib` says
`drawsBackground="NO"`, so its absence turns the background off.
`NSFont`, `NSTabViewItems`, `NSSelectedTabViewItem` (one of the items);
the tab view's `NSSubviews` is the selected item's view, which selecting
it shows (once). `NSAllowTruncatedLabels` is read and not applied.
`NSTabViewItem`: `NSIdentifier`, `NSLabel`, `NSView`; `NSColor` is read
and not applied, `NSTabView` (the tab view, which adds the item).

**The nib's records and entries their owner reads.** `NSObjectsKeys` and
`NSObjectsValues` list every object of the nib, the cells their controls
read included (279 references to pop-up cells). Those entries are not
decoded there: the pair is dropped from the records, which then hold the
objects a program can reach. Only the records' own elements are treated
so; collections inside them are decoded as anywhere else.

**`NSButtonImageSource`.** One entry serves all the check boxes of a nib
(two nibs have several check boxes sharing one), so it is decoded as a
shared value, its image name (`NSSwitch` or `NSRadioButton`), not as an
entry its owner reads.

## 12. Scroll views, tables, text views (APPKIT.md A9c4a)

`cocoa/nibtables.nc`. Learned from the 27 scroll views of the material,
their clip views and scrollers, its 8 tables and outlines with their 29
columns, and its 5 text views with their text system; the flag bits from
those paired with their `.xib` elements by frame.

**Scroll views.** A scroll view's parts come from their own keys:
`NSContentView` (an `NSClipView`), `NSHScroller` and `NSVScroller`
(`NSScroller`s). Its `NSSubviews` lists the same parts again (in all 27,
nothing else), so it is not read: the scroll view lays its parts out
itself. `NSsFlags`:

| Bits | Meaning | Evidence (`.xib`) | Applied |
|---|---|---|---|
| 0–1 | the border type (0 none, 1 line, 2 bezel, 3 groove) | `borderType` exactly | `setBorderType:` |
| 4 | hasVerticalScroller | exactly | yes |
| 5 | hasHorizontalScroller | exactly | yes |
| 9 | autohidesScrollers | exactly | yes |
| 11, 17 | set in all 27 | not shown | no |
| 16 | usesPredominantAxisScrolling | exactly | no (no setting in Quasar) |

`NSScrollAmts` is four big-endian floats: the page scroll for each
direction, then the line scroll; both directions are equal in the
material, and Quasar keeps one of each (`setPageScroll:`,
`setLineScroll:`); amounts that differ fail. `NSMagnification` must be 1
(all 27: Quasar's scroll views do not magnify); `NSMaxMagnification` and
`NSMinMagnification` (4 and 0.25 everywhere) are read and not applied.
`NSGestureRecognizers` holds one `NSPanGestureRecognizer` per scroll
view, an entry the scroll view reads: its action must be
`_panWithGestureRecognizer:` (all 27, the scroll view's own panning);
target, delegate and touch settings are read and not applied.
`NSHeaderClipView` and `NSCornerView` (a table's header clip view and the
`_NSCornerView` beside it) are Quasar's own (A7a): read, not applied.

**Clip views.** `NScvFlags`: bit 2 drawsBackground, bit 1 set where the
`.xib` says `copiesOnScroll="NO"`; others fail. `NSDocView` (a view),
`NSBGColor`. Read and not applied: `NSBounds` (the scroll position; a
document shows from its origin), `NSCursor` (an `NSCursor` of type 0,
only beside text views, whose cursor Quasar's text view sets itself),
`NSAutomaticallyAdjustsContentInsets`.

**Scrollers.** `NSsFlags`: bit 0 horizontal (Quasar's scroll view gives
its scrollers their direction), bit 8 the small size; others fail.
`NSCurValue`. The target and action (`_doScroller:` to the scroll view in
all) are the scroll view's business and not applied.

**Tables and outlines.** `NSTvFlags`:

| Bit | Meaning | Evidence (`.xib`) | Applied |
|---|---|---|---|
| 15, 21, 22, 25 | | not shown (25 in all 8) | no |
| 23 | usesAlternatingRowBackgroundColors | exactly | yes |
| 24 | autosaveTableColumns | exactly | no (no setting in Quasar) |
| 26 | allowsColumnSelection | exactly | yes |
| 27 | multipleSelection | exactly | yes |
| 28 | emptySelection | exactly | yes |
| 29 | a horizontal grid line | with `NSGridStyleMask`, which is applied | no |
| 30 | columnResizing | exactly | no (no setting in Quasar) |
| 31 | columnReordering | exactly | no (no setting in Quasar) |

Applied: `NSTableColumns` (each an `NSTableColumn`), `NSHeaderView` (an
`NSTableHeaderView`; a table without one has no header),
`NSRowHeight`, `NSIntercellSpacingWidth` and `NSIntercellSpacingHeight`,
`NSBackgroundColor`, `NSGridStyleMask`,
`NSTableViewSelectionHighlightStyle`, `NSTableViewStyle` (A12b: 0 to 4,
another value fails; Sparkle 2.9.4's 10.13 variant has 4, plain),
`NSOutlineViewIndentationPerLevelKey`. `NSDataSource` and `NSDelegate`
are connections (A9d) and must not be archived as objects: absent, nil,
or the string `$null` (VLC's keyed archives point at a second `$null`
string instead of the format's nil). Read and not applied:
`NSGridColor`, `NSColumnAutoresizingStyle`, `NSAutosaveName`,
`NSAllowsTypeSelect`, `NSCornerView`, the dragging masks and style,
`NSTableViewGroupRowStyle`, `NSTableViewRowSizeStyle`,
`NSOutineViewStronglyReferencesItems` (the archive's spelling),
`NSOutlineViewAutoresizesOutlineColumnKey`.
`NSTableViewArchivedReusableViewsKey` holds the cell views' nibs
(`NSNib` objects, 5 tables), which A9d loads; until then such a table is
refused, naming `NSNib`. `NSTableHeaderView`: `NSTableView` (the table)
is read and not applied.

**Columns.** `NSTableColumn` `-initWithCoder:`: `NSIdentifier`,
`NSWidth`, `NSMinWidth`, `NSMaxWidth`, `NSResizingMask`, `NSIsEditable`;
`NSHeaderCell`, an `NSTableHeaderCell` the column reads, gives the title
(`NSContents`); its font, colours, cell flags (checked as for other
cells, §10) and border shape are read and not applied (Quasar's header
view draws the titles). `NSDataCell` is the cell of a cell-based table
(27 `NSTextFieldCell`s, 2 `NSImageCell`s): Quasar's tables are view-based
(A7a), so it is decoded and not applied (an image cell is read by the
column, its flags checked). `NSIsResizeable` (given by
`NSResizingMask`) and `NSTableView` are read and not applied.

**Text views.** An `NSTextView` keeps its settings in an
`NSTextViewSharedData` and its text in an `NSTextContainer`, its
`NSLayoutManager` and that one's `NSTextStorage`: entries the text view
reads, as Quasar's text view keeps its own text system (A7d).

- `NSTVFlags`: bits 1, 2, 7 in all 5 and 6 where the `.xib` says
  `editable="NO"`, which the shared data's flags give; read, not applied;
  others fail. `NSMaxSize`, `NSMinize` (the archive's spelling of the
  minimum size), `NSTextViewTextColor`; `NSDelegate` must be nil.
- `NSTextViewSharedData` `NSFlags`: bit 0 selectable, 1 editable, 8
  drawsBackground (applied); 5 and 6 `usesFontPanel` and `usesRuler`
  (Quasar has neither), 26 probably spelling correction, and 2, 7, 9,
  11, 13, 17, 24, 25 not shown: read, not applied; 14 and 18 (R4c,
  REAL_APPLICATIONS.md) only in the two text views of Platypus 5.3's
  `ScriptExec` `MainMenu.nib`, whose `.xib` alone among those studied
  (with Platypus's own four text-view nibs) says `linkDetection="YES"`
  and `allowsDocumentBackgroundColorChange="YES"` (which bit is which is
  not shown): read, not applied, as Quasar's text view does neither;
  others fail.
  `NSBackgroundColor`, `NSInsertionColor`. `NSLinkAttributes` and
  `NSSelectedAttributes` are decoded (their cursors and colours checked)
  and not applied: Quasar's text view has no such settings. Must be nil:
  `NSDefaultParagraphStyle`, `NSMarkedAttributes`, `NSTextFinder`,
  `NSTextHighlightAttributes`. Read and not applied: `NSMoreFlags`,
  `NSAutomaticTextCompletionDisabled`, `NSPreferredTextFinderStyle`,
  `NSTextCheckingTypes`, `NSWritingToolsFlags`.
- `NSTextContainer` `NSTCFlags`: bit 0, the container follows the text
  view's width (all 5, as Quasar's does); a container without it fails.
  `NSWidth`, `NSMinWidth` and `NSTextView` are read and not applied;
  `NSTextLayoutManager` must be nil.
- `NSLayoutManager` `NSLMFlags`: bits 1, 2, 5, 6 in all, 7
  `allowsNonContiguousLayout`: read, not applied; others fail.
  `NSTextContainers` (the text view's) is read and not applied;
  `NSDelegate` must be nil.
- `NSTextStorage`: `NSString` (the text, `setString:`), `NSAttributes`
  (one dictionary, set on the whole text); `NSDelegate` must be nil.

**Cursors.** `NSCursor` `-initWithCoder:` reads `NSCursorType` 13 alone:
it appears only in link-attribute dictionaries, whose documented default
cursor is the pointing hand, which it returns. The other type in the
material (0, a clip view's cursor) is not guessed: the clip view skips
it, and any other cursor fails naming `NSCursorType`.

**Image views.** `IBNSShadowedSymbolConfiguration` (Interface Builder's
record of a symbol configuration, nil where present) is read and not
applied.

## 13. Constraints, split views, stack views (APPKIT.md A9c4b)

`cocoa/nibstack.nc`. Learned from the 3,200 constraints of the material,
its 3 split views and 27 stack views; the standard space from the 201
symbolic constraints of the paired `.xib` files.

**Constraints.** `NSLayoutConstraint` `-initWithCoder:` makes the
constraint Quasar's Auto Layout (A7c) makes from `NSFirstItem`,
`NSFirstAttribute`, `NSRelation` (absent: equal), `NSSecondItem`,
`NSSecondAttribute`, `NSMultiplier` (absent: 1), `NSConstant` (absent: 0)
and `NSPriority` (absent: required, 1000); `NSLayoutIdentifier`. The
attributes and the constant are archived twice (`NSFirstAttributeV2`,
`NSSecondAttributeV2`, `NSConstantV2`, equal in all 3,200); copies that
disagree fail. The items must be views, the attributes ones A7c provides
(left to centerY; and since A12b `lastBaseline` and `firstBaseline`,
11 and 12: they are in 46 constraints of 7 studied nibs, Cyberduck's
`Navigation`, 5 of VLC's and Sparkle's `SUUpdateAlert`, all with
constant 0 and none with the standard space, which on a baseline fails as
Quasar's standard spaces are between edges), paired on one axis.
`NSShouldBeArchived` (YES in all) is read and not applied. A view's
`NSViewConstraints` are installed on it after its class's own keys (a
stack view's arranged views are its subviews only then), each with its
items in the view's subtree; others fail.

**The standard space.** 195 constraints have `NSSymbolicConstant`
`NSSpace` and no constant: the system's standard space, whose value
neither the nib nor Apple's documentation gives (the Auto Layout Guide
names "standard space" without a number). The paired `.xib` files record
the space Interface Builder showed for each, and Quasar uses what they
show for most:

| Between | Quasar | The `.xib` files' 201 |
|---|---|---|
| a view and its superview's edge | 20 | 20 in 107, 12 in 1 (a tab view's top) |
| siblings | 8 | 8 in 82, 12 in 8 (two push buttons side by side), 20 in 2, 6 in 1 |

So 189 of 201 match; the 12 others are laid out up to 12 points off
where macOS puts them. The alternatives were refusing every nib with a
symbolic constraint (most of the Auto Layout nibs of the material), or
rules per control kind that the 12 exceptions are too few to establish;
the measured rule is the recommendation and is what Quasar does.

**Split views.** `NSIsVertical`, `NSDividerStyle` (absent: thick, the
default, which the `.xib` leaves out; 1-3 else fails).
`NSDoesNotArrangeAllSubviews` with `NSArrangedSubviews` listing every
subview in order (the one such split view) lays out as arranging all,
which Quasar does; another set fails. Read and not applied (A7c has
neither): `NSHoldingPriorities` (subview index to priority, only where
not 250), `NSAutosaveName`. A split view's subviews are its
`NSSubviews`.

**Stack views.** `NSStackViewOrientation`, `NSStackViewAlignment` (an
`NSLayoutAttribute`: 12, firstBaseline, in 15 of the 27, which Quasar's
stack view aligns by in a row since A12b; in a column it keeps it and
aligns nothing), `NSStackViewdistribution`
(the archive's spelling), `NSStackViewSpacing`,
`NSStackViewEdgeInsets.top`/`.left`/`.bottom`/`.right`,
`NSStackViewDetachesHiddenViews`, `NSStackViewHorizontalHugging`,
`NSStackViewVerticalHugging`. The clipping resistances must be required
(1000, all 27: Quasar's stack views do not clip), and
`NSStackViewHasFlatViewHierarchy` YES (all 27: the views are the stack
view's subviews). `NSStackViewSecondaryAlignment` (not shown by the
`.xib`) is read and not applied. The views are in
`NSStackViewBeginningContainer`, an `NSStackViewContainer` the stack view
reads: its `NSStackViewContainerNonDroppedViews` become the arranged
views, in order (the same views as the stack view's `NSSubviews`, which
is therefore not read); its `NSStackViewContainerStackView` must be the
stack view; custom spacing and visibility priorities must be nil (all
27); its own view keys are read and not applied (Quasar makes no
container view). Centre and trailing containers (none in the material)
fail.

**Custom views and their constraints.** An `NSCustomView`'s object is the
entry's object before its keys are read, so that its constraints can
name it (6 nibs, whose root view is a custom view with constraints to
itself, were refused as a cycle until this was done).

## 14. Every nib compared with its `.xib` (APPKIT.md A9c5)

Each of the 52 nibs is decoded by Quasar (`tests/validate/nibobjects`,
offscreen, with a home of its own so that no saved window frame applies)
and either decodes whole or is refused with one reason, recorded in
`tests/appkit/nibs/expected/decoding.txt` (the 7 committed nibs) and
`decoding-material.txt` (the 45 fetched ones: paths and class names
only). 19 decode: Sparkle's `SUStatus`, 9 of Cyberduck's and 9 of VLC's.
The other 33 are refused at a program's class (18), a class outside §2
(13), or a baseline constraint (2); APPKIT.md's A9c4b record lists them.

A decoded nib's objects are printed in a canonical form, and
`tools/xibobjects.py` (a study aid in Python, like `nibprobe.py`) prints
its `.xib` in the same form:

- the top-level objects other than the placeholders, sorted;
- a window's class, title and content size, then its content view's
  subviews;
- a view's class, frame, `hidden`, and title (a button's, a box's, a
  pop-up's selected item's, a text field's string), then its subviews,
  sorted; a scroll view's document view, a tab view's items with their
  views' subviews, a stack view's arranged views, a box's content view's
  subviews, a table's columns (identifier, title);
- a menu's title and items (title, key equivalent, separator, submenu).

Where the nib compiler changes what the `.xib` says, the form leaves it
out, as the archive is what Quasar reads:

| Left out | Why (seen in the material) |
|---|---|
| sibling order | the nib's `NSSubviews` are not in the `.xib`'s order (Cyberduck's `Task`: reversed) |
| a window's position | the compiler places windows for the building machine's screen (`NSScreenRect` {3008, 1667} in Cyberduck's nibs, where the `.xib` has its own) |
| the frames of views laid out by Auto Layout | `translatesAutoresizingMaskIntoConstraints="NO"`: the nib stores the frame Interface Builder computed for macOS's control sizes (Cyberduck's `Connection`: a push button {421, 13, 86, 32} in the `.xib`, {421, 20, 86, 24} in the nib) |
| a scroll view's document view's frame | sized by its scroll view and its content: AppKit when it tiles, Quasar's tables and text views already when they are decoded (VLC's `AddonManager`: the table 199 high archived, 204 in Quasar, its clip view's height) |

With those rules, 18 of the 19 decoded nibs give the same text as their
`.xib`. Cyberduck's `Edit` differs in one line: its root view is {0, 0,
400, 48} in the `.xib` and {0, -8, 400, 56} in the nib (the compiler's
adjustment for the stack view inside it), which Quasar decodes as
archived. `SUStatus`, the one committed nib that decodes, is compared by
the suite (`expected/sparkle-1.16.0_SUStatus.objects.txt`, written by
the tool from the committed `.xib`); the fetched material by
`tests/appkit/nibs/compare.sh`, which needs the projects' sources (not
fetched, as they are not committed either).

Two decoding faults the comparison found, both fixed: a split view
divided its subviews again when its direction was decoded (AppKit keeps
the archived frames until the split view is laid out), and nothing kept
a decoded window from taking a frame an earlier run had saved under its
autosave name (the suite now gives each run a home of its own).

## 15. Loading (APPKIT.md A9d)

`cocoa/nibload.nc` loads a nib as Apple's Resource Programming Guide
("The Nib Object Life Cycle") describes for macOS: the objects are
decoded (§8–§13, File's Owner the owner given), the connections made in
the nib's order, `awakeFromNib` sent, and the windows the nib marks
visible at launch shown. The entry points: `NSNib`
(`initWithNibNamed:bundle:`, `initWithNibData:bundle:`,
`instantiateWithOwner:topLevelObjects:`), `-[NSBundle
loadNibNamed:owner:topLevelObjects:]`, `NSApplicationMain`
(`NSMainNibFile`, the application as File's Owner),
`NSViewController`'s `loadView` (its `nibName` in its `nibBundle`, the
controller as File's Owner), `NSWindowController`'s `loadWindow` (its
window nib in the main bundle, its owner as File's Owner), and
`NSDocument`'s `makeWindowControllers` (a window controller for
`windowNibName`, the document as owner).

| Connector | What Quasar does |
|---|---|
| `NSNibOutletConnector` (1434 in the material) | The source's `set<Label>:` when it answers it; else its object instance variable `<label>` or `_<label>`, set without a retain (as `object_setIvar` sets a variable whose memory management is not known); else logged ("could not connect the outlet ...") and not made |
| `NSNibControlConnector` (632) | `setTarget:` (nil when the destination is First Responder, which the nib archives as nil) and `setAction:` on the source; a source without them is logged |
| `NSIBUserDefinedRuntimeAttributesConnector` (34) | `setValue:forKeyPath:` for each key path and value |
| `NSNibConnector` (27) | Nothing: all 27 are Interface Builder's note that a stack view decodes before other connections ("Encoding NSStackView requires being decoded before other connections") |
| `NSNibBindingConnector` (48 in 5 nibs) | Made with `bind:toObject:withKeyPath:options:` (A11a, §16), after the binding its `NSPreviousConnector` names; a binding, option or value transformer Quasar does not have refuses the nib by name |
| `NSIBHelpConnector` (3) | Since R4c (REAL_APPLICATIONS.md): one whose `NSFile` is `NSToolTipHelpKey` is how Interface Builder archives a tool tip, and becomes the destination's `setToolTip:` with `NSMarker` (logged and not set when the destination has no `setToolTip:`); every one in Platypus 5.3's nibs is of this kind. Any other is refused: Quasar has no help anchors (`NSHelpManager`) |

A refused nib is refused before anything is connected or awakened. The
menu named `_NSMainMenu` becomes the application's main menu when the
application is File's Owner. `awakeFromNib` goes once to each object
in the nib's order of its objects, then to File's Owner when the nib
does not list it (NSObject's documentation: File's Owner gets it for
each nib it loads); Apple documents no order, Quasar keeps this one.
The windows in `NSVisibleWindows` get `makeKeyAndOrderFront:`.

The top-level objects (whose parent is File's Owner; the placeholders
left out) are given in the `topLevelObjects` array, autoreleased; when
the caller does not ask for them, Quasar keeps them for the process
(an outlet made through an instance variable does not retain them).
`NSApplicationMain` keeps the main nib's.

Finding a nib: the name (with or without `.nib`) through
`pathForResource:ofType:` (the resources, then the localization's,
`Base.lproj` and the development region's `.lproj`, F3c). A nib that is
a directory holds `keyedobjects.nib`, or `keyedobjects-N.nib` per macOS
version (Sparkle 2.9.4: 101300 and 110000): Quasar takes
`keyedobjects.nib`, else the highest N not above the version it reports
(11.6: 110600). Storyboards (`NSMainStoryboardFile`) are not in the
material and not provided: `NSApplicationMain` stops with status 5.

A table's archived cell nibs (`NSTableViewArchivedReusableViewsKey`, an
identifier-to-`NSNib` dictionary) are registered as
`registerNib:forIdentifier:` registers them, and `makeViewWithIdentifier:
owner:` instantiates the nib for an identifier with no view to reuse,
returning its first top-level view with the identifier set. The
archived `NSNib` holds the nib's bytes in `NSNibFileData`; it must be
keyed (`NSNibFileIsKeyed`) with no images or sounds of its own
(`NSNibFileImages`, `NSNibFileSounds` nil and their blobs empty, all 5);
`NSNibFileUseParentBundle` is read and the main bundle used.

Results (A9d): of the 19 studied nibs that decode, 17 loaded for no
owner; 2 were refused for their bindings (Sparkle's `SUStatus` and VLC's
`TimeSelectionPanel`). Since A11a all 19 load (§16):
`tests/appkit/nibs/expected/loading.txt` and `loading-material.txt`. The AppKit suite's `NibApp.app`
(`programs/nibapp.m`) starts from a main nib `tests/validate/mainnib.nc`
writes, with its delegate, window, button action and main menu from the
nib.

## 16. Bindings (APPKIT.md A11, AD-14)

An `NSNibBindingConnector` holds the bound object (`NSSource`), the
binding's name (`NSBinding`), the observed object (`NSDestination`),
the key path (`NSKeyPath`), the options (`NSOptions`, a dictionary, or
none), Interface Builder's label (`NSLabel`: "value: self.title") and,
for some, the binding made before it (`NSPreviousConnector`: Sparkle's
progress bar binds `maxValue` before `value`). The loader makes each
with `bind:toObject:withKeyPath:options:` (`cocoa/bindings.nc`) in the
nib's order of its connections, a binding's previous connector first,
each once.

Before anything is connected, a nib is refused, the binding named, for:
a binding Quasar does not provide for the bound object's class (until
A12c the material's `predicate` binding of `NSSearchField`); an option key Quasar does
not know; an `NSValueTransformerName` with no transformer; a binding
with no source or destination (a binding to File's Owner in a nib
loaded for no owner). What each binding sets, and the options, are in
APPKIT.md's A11a record and `cocoa/bindings.nc`.

The bindings in the material (48 connectors in 5 nibs) and in the
committed nibs:

| Nibs | Bindings |
|---|---|
| VLC `TimeSelectionPanel`, `VideoEffects`, `ConvertAndSave`, `Open` | `value` of `NSStepper` and `NSTextField` pairs to File's Owner (`self.jumpTimeValue` ...); the text fields of `ConvertAndSave` and `Open` with `NSContinuouslyUpdatesValue` |
| VLC `LogMessageWindow` | `value` of text fields to an `NSArrayController`'s `selection.<key>` (`NSNoSelectionPlaceholder`, `NSAllowsEditingMultipleValuesSelection`) and to table cell views' `objectValue.<key>`; `NSTextView` `value`; `NSSearchField` `predicate`; `NSTableView` `content` and `selectionIndexes`; the controller's `contentArray` (A11c) |
| Sparkle 1.16.0 `SUStatus` | `value` of an image view, two text fields and a progress bar; `maxValue`; `title` of a button and the window; `hidden` with `NSIsNil` |
| Sparkle `SUAutomaticUpdateAlert` | `value` of a checkbox to `NSUserDefaultsController` `values.SUAutomaticallyUpdate`; `value` of an image view and two text fields to File's Owner |
| Sparkle `SUUpdatePermissionPrompt` (1.16.0, 2.9.4) | `NSArrayController` `arrangedObjects.displayKey`; `hidden` with `NSNegateBoolean`; `NSNullPlaceholder`, `NSValidatesImmediately` (A11c) |

Results (A11a): `SUStatus` and `TimeSelectionPanel` load (the others
that bind still stop at a class: `NSUserDefaultsController`,
`NSArrayController`, `WebView`, `NSSearchField`). The AppKit suite's
`bindings.m` loads `SUStatus.nib` for an owner with the properties its
bindings name and checks the bound window title, button title, progress
bar, image, text fields and the status field's `hidden` (through
`NSIsNil`) as the owner changes.

`NSUserDefaultsController` (A11b) is in 8 nibs of the material
(Cyberduck's `Preferences`, VLC's `MainMenu` and others) and 6 of the
committed nibs (Sparkle's and Breakpad's); in each that Quasar decodes
it is Interface Builder's shared controller, an entry with only
`NSSharedInstance` (YES). Quasar decodes it as
`+sharedUserDefaultsController`, so every nib's bindings to `values.<key>`
reach the application's standard user defaults. An entry that is not the
shared one was refused by name in A11b; since A11c (Sparkle's
`SUUpdatePermissionPrompt` nibs have one, with `NSAppliesImmediately`
and `NSDeclaredKeys`, which nothing binds to) it is a new controller for
the standard user defaults; `NSDeclaredKeys` is read (an array of
strings, else refused) and not applied. Results (A11b):
Sparkle's `SUAutomaticUpdateAlert`, Cyberduck's `Preferences` (15
top-level objects) and VLC's `MainMenu` (6) now load: 22 of the 52
studied nibs. `bindings.m` loads `SUAutomaticUpdateAlert.nib` for an
owner and checks the checkbox bound to the shared controller against the
user defaults, both ways.

`NSArrayController` (A11c) is in the 3 committed
`SUUpdatePermissionPrompt` nibs (Sparkle 1.16.0, and 2.9.4's two
variants) and VLC's `LogMessageWindow`; no nib of the material has an
`NSObjectController` of its own. The keys: `NSEditable`,
`NSAutomaticallyPreparesContent`, `NSAvoidsEmptySelection`,
`NSPreservesSelection`, `NSSelectsInsertedObjects`,
`NSClearsFilterPredicateOnInsertion`, `NSFilterRestrictsInsertion`,
`NSAlwaysUsesMultipleValuesMarker`, `NSAutomaticallyRearrangesObjects`
(all written only when YES), `NSObjectClassName` (resolved when
`newObject` makes an object), `NSDeclaredKeys` (read, not applied) and
`_NSManagedProxy` (Core Data's placeholder, an entry with no keys; read,
not applied). Sparkle's controller binds `contentArray` to File's
Owner's `systemProfileInformationArray`; its table's two columns bind
`value` to `arrangedObjects.displayKey` and `arrangedObjects.displayValue`.
Quasar's tables are view-based: a column's `value` binding gives the
cell view's `objectValue` and its text field's value; the cell-based
nib's data cells are read and not drawn (A9c4). The tables' `content` and
`selectionIndexes` bindings (VLC's) are made too.

Survey (A11d, 2026-12-28): 17 of the 52 studied nibs have bindings (95
connectors: 48 in 5 nibs of the material, 47 in 7 committed nibs) or a
controller (`NSUserDefaultsController` in 14, `NSArrayController` in 4).
7 of them load: Sparkle's `SUStatus`, `SUAutomaticUpdateAlert` and
`SUUpdatePermissionPrompt` (1.16.0, and 2.9.4's macOS 11 variant),
Cyberduck's `Preferences`, VLC's `MainMenu` and `TimeSelectionPanel`.
The other 10 stop before their bindings are made, at something else:
an application's own class (Breakpad's `LengthLimitingTextField`,
Cyberduck's `CDListView`, VLC's `VLCHUDSegmentedCell` in two nibs,
`VLCDragDropView`, `VLCFSPanelDraggableView`), `WebView` (Sparkle's
`SUUpdateAlert`; loaded since R4b, REAL_APPLICATIONS.md RD-5), `NSToolbar` (VLC's `LogMessageWindow`),
`NSTableViewStyle` (Sparkle 2.9.4's 10.13 variant; loaded since A12b),
or a constraint attribute (VLC's `Open`; since A12b it stops at its own
classes). Their bindings, read from the decoded graph
(`nibcheck --dump`), are all ones Quasar provides (`value`, `hidden`,
`contentArray`, a table's `content` and `selectionIndexes`, a column's
`value`), with options and transformers it knows (`NSValueTransformerName`
with `NSNegateBoolean` or `NSIsNil`, `NSContinuouslyUpdatesValue`,
`NSNullPlaceholder`, `NSValidatesImmediately`, `NSNoSelectionPlaceholder`,
`NSAllowsEditingMultipleValuesSelection`, `NSConditionallySetsEditable`),
and, from A12c, the `predicate` binding of `LogMessageWindow`'s
`NSSearchField` (with `NSPredicateFormat` and `NSDisplayName`).

## 17. Loading with stand-ins (APPKIT.md A12a, AD-15)

Most studied nibs name classes of their application (Cyberduck's
`CDListView`, VLC's `VLCHUDTextFieldCell` ...), which only the
application's program defines, and the loader refuses the first one by
name. To see what a nib needs of Quasar past those,
`nibobjects --stand-ins FILE` loads it with an empty subclass standing
in for each such class, of the base class the nib records for it:

| The refusal | The stand-in's superclass |
|---|---|
| `class X (a subclass of Y) is not available` (an `NSClassSwapper`) | `Y` |
| `class X (a custom object) is not available` | `NSObject` |
| `class X (a custom view) is not available` | `NSView` |
| `class X (NSWindowClass) is not available` (a window template) | `NSWindow` |

A stand-in answers nil for keys it does not have and ignores values set
for them, as the stand-in owner does (bindings to it can be made); the
outlets the application's class would have are logged as not made. A
class whose name begins with NS is never stood in (VLC's `NSFontManager`
custom object, Cyberduck's `NSTokenField` class swapper stay refused:
the swapper is refused for its cell since A12d),
nor a plain unknown class (`WebView` was the example until R4b made
it a class, REAL_APPLICATIONS.md RD-5), nor one whose base Quasar does
not have as a class (subclasses of `NSPopUpButtonCell`: Quasar's pop-up
button reads its cell's entry, A9c3; subclasses of `NSSliderCell`,
`NSStepperCell` and `NSSegmentedCell` were refused so until A13c made
them classes). The
results are `tests/appkit/nibs/expected/standins.txt` and
`standins-material.txt`: 28 of the 52 nibs load so (A12a), 30 since
A12b, 33 since A12c, 34 since A12d, 39 since A13c; APPKIT.md's
AD-15 lists what stops the rest. A nib loaded with stand-ins is not its
application's interface: the stand-ins have none of the application's
behaviour.
