# AppKit: plan for windows, views, events and controls

Status: plan of 2026-12-22; **A1 done** (2026-12-25: the run loop waits
on descriptors, CFFileDescriptor, dispatch read and write sources);
**A2 done** (2026-12-26: CoreGraphics draws with cairo; paths, colours,
gradients, images, ImageIO PNG and JPEG, blend modes, shadows,
transparency layers); **A3 done** (2026-12-26: CoreText over Pango,
HarfBuzz and fontconfig; `NSFont`, `NSFontDescriptor`,
`NSParagraphStyle`, string drawing); **A4 done** (2026-12-26:
the application core, offscreen: views, windows, events, the
application, drawing classes); **A5 done** (2026-12-26: windows on the
desktop through GTK 4, input, cursors, full screen, the pasteboard over
the clipboard, the appearance from the session); **A6 done**
(2026-12-27: cells and controls, text fields with a field editor,
sliders, steppers, segmented controls, menus, key equivalents, menu
validation, context menus, pop-up buttons and the in-window menu bar);
**A7 done** (2026-12-27: scroll views, tables and outlines, Auto Layout
with Quasar's solver, stack, split and tab views, view and window
controllers, TextKit 1 and `NSTextView`); **A8 done** (2026-12-27:
panels, alerts, modal sessions and sheets, file panels, `NSWorkspace`,
frame autosave, documents, drag and drop within an application);
**A10 done** (2026-12-27: SDK samples, the class-by-class report, an
AppKit application on the QuasarOS desktop in the image test, the
validation runs); A9 (interface files) is in progress after owner
decision AO-3 (2026-12-28, §5, AD-11): **A9a done** (2026-12-28: the
material and the format notes, docs/NIBS.md); **A9b done** (2026-12-28:
both containers read into one graph, `support/nib.nc`); A9c (AD-13) in
progress: **A9c done** (2026-12-28: A9c5 every nib compared with its
`.xib`; A9c4 constraints, split and stack views, scroll views, tables,
text views; A9c3 windows and menus; A9c2 views and controls; A9c1 the
coder); **A9d done** (2026-12-28: nib loading); **A9 done** (2026-12-28,
A9e the record below). **A1–A10 are done.** A11 (Cocoa bindings,
AD-14): **A11a done** (2026-12-28: the binding core,
the controls' bindings, value transformers, bindings in nibs); **A11b
done** (2026-12-28: `NSController`, `NSUserDefaultsController`); **A11c
done** (2026-12-28: `NSObjectController`, `NSArrayController`, the
tables' bindings); **A11 done** (2026-12-28, A11d the record below).
A12 (the studied nibs' remaining AppKit classes, AD-15):
**A12a done** (2026-12-29: loading with stand-ins, the plan);
**A12b done** (2026-12-29: baseline constraints, `NSTableView`'s style);
**A12c done** (2026-12-29: `NSSearchField`, the `predicate` binding);
**A12d done** (2026-12-29: `NSMatrix`, `NSTokenField`); **A12 done**
(2026-12-29, A12e the record below). A13 (formatters, the slider and
segmented cells, AD-16) is in progress: **A13a done** (2026-12-29: the
formatter behaviour decoded right); **A13b done** (2026-12-30: cells'
formatters); **A13c done** (2026-12-30: the slider, stepper and
segmented cells); **A13 done** (2026-12-30, A13d the record below).
A14 (the pop-up button cell, the 10.0 formatter behaviour, AD-17) is
planned. It comes after the R milestones of REAL_APPLICATIONS.md (running
unmodified application binaries), which take up AppKit work as their
target applications need it.
Milestones A1–A11 in §4; records go in §7. Foundation is done (FOUNDATION.md, F1–F8).

Quasar runs no general macOS application today. This plan alone will not
change that either. Most applications distributed for macOS are also:
- written partly or entirely in Swift, or in C++ (they need libc++);
- built for arm64, or as universal binaries whose x86_64 slice Quasar could
  run;
- linked against other frameworks that are not planned here (§2, "Not in
  this plan").

What this plan aims for: Objective-C applications built with clang for
x86_64 that use AppKit's common classes open windows on the QuasarOS
desktop, draw, take keyboard and mouse input, show menus, controls, text,
tables, panels and documents, and are tested doing so. The first such
applications are the plan's own test programs and SDK samples. No
application distributed for macOS is promised by any milestone.

Rules that apply throughout (the project's rules, repeated here because
AppKit is where they are easiest to break):

- Written in NovaC from Apple's public documentation and from the
  observed behaviour of programs Quasar runs. Apple's AppKit,
  CoreGraphics, CoreText and QuartzCore binaries, headers and sources
  are not read, used or bundled.
- **No Apple interface assets or branding.** Quasar draws its own
  controls in the QuasarOS look (DESKTOP.md DD-6), not Aqua. Images that
  AppKit names (`NSImageNameCaution`, `NSImageNameFolder`, ...) are
  original drawings or come from the host's icon theme. Apple's fonts
  (San Francisco, Helvetica Neue, Lucida Grande, Menlo) are not bundled;
  their names are mapped to fonts on the host (AD-6).
- Other projects' code (GNUstep gui and back, Cocotron, Darling) is not
  copied unless its license has been inspected and the copy recorded
  (LANGUAGE_DECISIONS.md). None is planned to be copied.
- A class or method declared in the SDK is implemented and tested.
  Nothing is declared as a placeholder; what is missing stays
  undeclared, so a program using it fails to link with the SDK, or is
  refused at load (status 5) when built otherwise.
- Host libraries are called from NovaC through `extern "C"`
  declarations, as the desktop programs already call GTK 4
  (DESKTOP.md §3; LANGUAGE_DECISIONS.md LD-005). No C or C++ is added
  without a recorded LD decision.

## 1. Where things stand (checked 2026-12-22)

| Area | State |
|---|---|
| AppKit | One symbol, `NSBeep` (FRAMEWORKS.md §7). No class. Programs importing any other AppKit symbol are refused at load with the list. |
| CoreGraphics | 80 symbols (FRAMEWORKS.md §6): geometry, affine transforms, and RGB/gray 8-bit bitmap contexts that fill rectangles and ellipses by pixel centre, without antialiasing. No paths, strokes, clipping, images, gradients, text, `CGColor`, `CGColorSpace` beyond the two device spaces. Written in NovaC with no host library. |
| CoreText, QuartzCore, ImageIO | Nothing (API_COMPATIBILITY_MATRIX.md: planned). |
| Objective-C and Foundation | The runtime, ARC, blocks, exceptions, and Foundation's classes as COMPATIBILITY_REPORT.md §2b lists them: run loops and timers, notifications, KVC and KVO, `NSUndoManager`, `NSAttributedString`, keyed archives, `NSUserDefaults`, bundles. Foundation's classes are written so that guest subclasses' overrides are reached (native code sends messages for overridable methods); AppKit needs the same everywhere. |
| Run loop | `libraries/cf/runloop.nc` waits on a condition variable with a time limit. It cannot wait for a file descriptor, so a window-system connection cannot wake it. `CFFileDescriptor` and dispatch file-descriptor sources are not provided (FOUNDATION.md F5a: planned). `CFRunLoopObserver` exists (F5b). *Corrected 2026-12-25: the first version of this plan said observers were missing; A1 found them.* (A1 since changed the wait: §7.) |
| Main thread | The guest's main thread is the process's main thread (`objc/fthread.nc` `is_main`), which GTK also requires. |
| Host (QuasarOS image) | GTK 4.18, GLib 2.84, cairo 1.18, Pango 1.56, HarfBuzz 10.2, FreeType 2.13, fontconfig 2.15, gdk-pixbuf, libpng, libjpeg, libwayland-client 1.23, xkbcommon 1.7, Xwayland. Fonts: DejaVu only. No xdg-desktop-portal, no input-method framework (IBus, Fcitx), AT-SPI libraries present. |
| Desktop | labwc 0.8.3 (wlroots, Wayland), QuasarOS's panel, launcher, dock, settings and dark and light themes (DESKTOP.md D1–D7). Desktop tests already start labwc headless with the pixman renderer (`desktop/tests/windows.sh`, `dock.sh`), and the image test takes screen dumps in QEMU. |
| Tools | No Xcode, no `ibtool`, no Mac: nib files cannot be compiled here, and no program's appearance can be compared with macOS. |

## 2. What AppKit is

Grouped by what each part depends on. The lists are the scope of the
plan; each milestone's record will say what was done and what is
planned.

| Area | Classes and functions | Depends on | Milestone |
|---|---|---|---|
| Waiting for the window system | `CFRunLoop` waiting on file descriptors and a wake-up descriptor; `CFFileDescriptor`; dispatch read and write sources (`CFRunLoopObserver` already existed, F5b) | — | A1 |
| Drawing | `CGPath`, `CGMutablePath`, stroking (width, caps, joins, dashes, miter limit), fill rules, antialiasing, clipping to paths and rectangles, `CGColor`, `CGColorSpace` (sRGB, generic gray, device), `CGGradient` (linear, radial), `CGImage` from data providers and bitmap contexts, `CGImageSource`/`CGImageDestination` for PNG and JPEG (ImageIO), blend modes, shadows, transparency layers, `CGLayer` (planned) | — | A2 |
| Text | `CTFont` (by name and descriptor, metrics, glyphs), `CTFontDescriptor`, `CTLine` and `CTRun` (shaping, typographic bounds, drawing), `CTFramesetter` and `CTFrame` (wrapping in a rectangle), `CTParagraphStyle`; `NSFont`, `NSFontDescriptor`, `NSFontManager` (basic); the attribute keys `NSFontAttributeName`, `NSForegroundColorAttributeName`, `NSParagraphStyleAttributeName`, ...; `NSParagraphStyle`; `-[NSString drawAtPoint:withAttributes:]`, `sizeWithAttributes:`, `boundingRectWithSize:...` | A2 | A3 |
| Application core | `NSApplication` (`NSApp`, `NSApplicationMain`, delegate, `run`, `stop:`, `terminate:`, `sendEvent:`, `nextEventMatchingMask:...`, activation), `NSResponder` and the responder chain, `NSEvent` (mouse, key, scroll, flags-changed, application-defined; modifier flags; key codes; `addLocalMonitorForEventsMatchingMask:`), `NSWindow` (frame and content, title, style mask, key and main window, `makeKeyAndOrderFront:`, close, miniaturize, zoom, delegate, first responder, field editor), `NSView` (hierarchy, frame and bounds, flipped coordinates, coordinate conversion, `drawRect:`, `setNeedsDisplay:`, `displayIfNeeded`, hit testing, `NSTrackingArea`, cursor rectangles), `NSGraphicsContext`, `NSColor` (RGB, gray, named and dynamic system colours), `NSBezierPath`, `NSImage` (from files, bundles, data and drawing; `imageNamed:`), `NSAffineTransform`, `NSScreen`, `NSCursor`, `NSAppearance` (aqua and darkAqua names, mapped to QuasarOS's light and dark) | A1–A3 | A4 |
| The window system | Each `NSWindow` shown in a host window on the QuasarOS desktop: drawing, resizing, closing, minimizing, full screen, scale factor; pointer, scroll and keyboard events (xkbcommon key codes to macOS virtual key codes and characters; dead keys; input methods through GTK); `NSPasteboard` (the general pasteboard: strings, RTF planned, PNG and TIFF images, file URLs) over the Wayland clipboard; cursors; `NSScreen` from the outputs; the appearance from the session's theme | A4 | A5 |
| Controls and menus | `NSControl`, `NSCell` (as far as controls need it), target and action, `NSButton` (push, check box, radio, image), `NSTextField` (labels and editable fields with a field editor), `NSSecureTextField`, `NSSlider`, `NSStepper`, `NSPopUpButton`, `NSSegmentedControl`, `NSProgressIndicator`, `NSColorWell` (planned), `NSImageView`, `NSBox`; the key view loop and focus rings; `NSMenu`, `NSMenuItem`, key equivalents, `validateMenuItem:` and `NSUserInterfaceValidations`, context menus, the application's main menu (AD-8) | A4, A5 | A6 |
| Containers, layout and text views | `NSScrollView`, `NSClipView`, `NSScroller`; `NSTableView` (view-based, data source and delegate, selection, sorting with `NSSortDescriptor`, columns), `NSOutlineView`; `NSSplitView`, `NSTabView`, `NSStackView`; Auto Layout (`NSLayoutConstraint`, layout anchors, intrinsic content size, priorities; a solver in NovaC); `NSViewController`, `NSWindowController`; `NSTextView` with `NSTextStorage`, `NSLayoutManager`, `NSTextContainer` (TextKit 1: editing, selection, undo through `NSUndoManager`, find planned) | A3, A6 | A7 |
| Panels, sheets and documents | `NSAlert`, sheets (`beginSheet:completionHandler:`), modal sessions (`runModalForWindow:`), `NSOpenPanel`, `NSSavePanel`, `NSDocument`, `NSDocumentController`, `NSWindow` frame autosave in `NSUserDefaults`, `NSWorkspace` (opening files and URLs with the host's handlers, icons for files), `NSSound` (planned), drag and drop within and between applications (`NSDraggingSource`, `NSDraggingDestination`) | A5–A7 | A8 |
| Interface files | Loading `.nib` files: `NSNib`, `-[NSBundle loadNibNamed:owner:topLevelObjects:]`, `NSApplicationMain`'s `NSMainNibFile`, outlets and actions; `NSCoding` for the AppKit classes the nibs contain | A4–A8; owner decision AO-3 | A9 |
| Validation | SDK headers and samples, an AppKit application in the image test, the report class by class | A1–A9 | A10 |

Not in this plan: Core Animation beyond `wantsLayer` drawing into the
view's own surface (no `CALayer` animations, transforms or filters);
OpenGL views (`NSOpenGLView`) and Metal; printing (`NSPrintOperation`);
PDF (`PDFKit`, `CGPDFContext`); accessibility (AT-SPI could carry it
later); services, `NSStatusBar` items, the dock tile beyond the
application's icon, AppleScript, Spotlight; Touch Bar; SwiftUI; Mac
Catalyst and UIKit; the Carbon and HIToolbox remnants; spelling and
grammar checking; the colour and font panels (planned after A10 if
needed).

## 3. Decisions

**AD-1. Language.** NovaC, as FOUNDATION.md FD-1: classes in `cocoa/`
(one module per area, `cocoa/app.nc`, `cocoa/window.nc`, `cocoa/view.nc`,
...), CoreGraphics in `graphics/`, CoreText in `graphics/text/`. Host
libraries (cairo, Pango, HarfBuzz, GTK 4, GLib) are called through
`extern "C"` declarations from NovaC.

**AD-2. Which library draws (CoreGraphics).** A2 needs paths, strokes,
antialiasing, clipping, gradients, images and later text.
- (a) Extend Quasar's own NovaC rasterizer: no dependency, every pixel
  under Quasar's control. Antialiased path filling, stroking with joins
  and dashes, gradients and image resampling are a large, well-trodden
  but error-prone body of work.
- (b) Draw with cairo, which the image already has (LGPL-2.1 or
  MPL-1.1, dynamically linked, as GTK uses it). CoreGraphics's state,
  paths, colour spaces and objects stay Quasar's (NovaC); cairo
  rasterizes. Cairo's model is close to Quartz 2D's (paths, CTM,
  premultiplied ARGB, operators, clipping), which is why GTK and other
  ports use it.
- (c) Draw with a GPU (EGL, Vulkan): fast, but needs a renderer, and
  headless tests would need a software GPU.

Recommendation: **(b)**. The existing renderer's output (pixel-centre
coverage, no antialiasing) stays exactly reproducible by drawing with
cairo's `CAIRO_ANTIALIAS_NONE` when a program turns antialiasing off;
with antialiasing on (macOS's default), expected images change, and the
tests that compare pixels compare with a tolerance and with exact
pixels where a shape's edges lie on pixel boundaries. A2 starts with a
prototype that runs the existing `draw.c` and `shapes.nc` samples and
the `tests/frameworks` graphics program both ways, to show this.

Prototype (2026-12-25), **decided (b)**. `graphics/cairo.nc` loads
libcairo.so.2 with `dlopen` on the first `CGBitmapContextCreate` and
calls it through one function-pointer type (System V passes integer and
double arguments in separate registers, so `call(f, six integers, eight
doubles)` reaches every cairo function used). The rectangle, ellipse
and clear operations of the existing renderer were rewritten over cairo,
and the old rasterizer removed. Results, with cairo 1.18.4:
- With antialiasing off, the `tests/frameworks` graphics program's
  ellipse and rotated square, and the `draw.c` and `shapes.nc` samples,
  give exactly the old renderer's pixels (cairo's non-antialiased fill
  also covers a pixel when its centre is inside).
- With antialiasing on (CoreGraphics's default, which Quasar now
  follows), edge pixels are partly covered; the samples, whose output is
  text, now turn antialiasing off, and the graphics program draws both
  ways.
- Half-transparent blue over red gives red 127 where the old renderer
  gave 128: pixman reduces the colour to 8 bits (alpha 128) before
  blending (255 × 127 / 255). The old documentation already allowed one
  step's difference; CoreGraphics's own value was not measured.
- Bitmaps in cairo's layout (premultiplied or skipped alpha first,
  32-bit little-endian) are drawn in place; the others (RGBA in memory
  order, gray) through a cairo image of the context's own, copied in and
  out around each drawing call.
- Without cairo (`QUASAR_CAIRO_LIBRARY` naming a missing file, in the
  tests) `CGBitmapContextCreate` returns NULL with a warning naming the
  package, and geometry still works; `quasar doctor` reports cairo's
  version or the warning.

**AD-3. How windows reach the desktop.**
- (a) GTK 4 as the backend: each `NSWindow` is a `GtkWindow` holding
  one drawing widget. Quasar draws the whole content view hierarchy,
  controls included, into that widget's cairo surface, and turns GTK's
  events into `NSEvent`s. GTK supplies the Wayland connection, the
  title bar (GTK's own or the compositor's; A5 records which labwc
  gives), scale factors, keyboard
  handling with xkbcommon, input methods (`GtkIMContext`), the
  clipboard and drag and drop (GDK), cursors and monitors.
- (b) A Wayland client of Quasar's own (xdg-shell, `wl_shm`,
  xkbcommon, `wl_data_device`, text-input): no toolkit in between, but
  everything GTK supplies is written again, and input methods and
  decorations are hard to get right.
- (c) AppKit controls as GTK widgets (`NSButton` as `GtkButton`):
  native look for free, but AppKit's model (subclassing `NSView`,
  overriding `drawRect:` and event methods, cells, its own layout) does
  not map onto GTK's widgets, and every control would behave like GTK's,
  not like AppKit's.

Recommendation: **(a)**. Quasar keeps AppKit's semantics (it owns the
views, drawing and event dispatch) and uses GTK only as the window,
input and clipboard layer. The desktop programs already bind GTK 4 from
NovaC (`desktop/gtk/gtk.nc`); A5 reuses that experience but not that
module (the emulator and the desktop are built separately).

**AD-4. Loading the host libraries.** `quasar` today needs only glibc
and libm, and command-line programs must keep running where no display
and no GTK exist (servers, the test chroot without a session).
- (a) Link `quasar` against GTK, cairo and Pango: simple, but every
  `quasar run` then needs them installed and loads them.
- (b) `dlopen` them on first use: CoreGraphics loads cairo when a
  program first draws; AppKit's GTK backend loads GTK when the first
  window is shown or `NSApplication` connects. A missing library gives
  a clear error at that point (and `quasar doctor` reports it), not a
  failure at start-up.

Recommendation: **(b)**, with the library names and versions checked
(`cairo_version`, `gtk_get_major_version`). The `quasar-emulator`
package `Recommends` them; the image installs them already.

**AD-5. One event loop.** GTK has GLib's main loop; AppKit programs run
`CFRunLoop` (through `NSApplication`'s `run`, modal loops, event
tracking and `nextEventMatchingMask:` in its own modes).
- (a) CFRunLoop is the master: each wait of the main thread's run loop
  also prepares, polls and dispatches GLib's main context
  (`g_main_context_prepare`, `query`, `check`, `dispatch`), so GLib's
  file descriptors and timeouts join the run loop's own. GDK's events
  become `NSEvent`s queued for `nextEventMatchingMask:`.
- (b) GLib is the master and CFRunLoop runs inside it: run-loop modes,
  nested loops and AppKit's tracking loops do not fit GLib's model.

Recommendation: **(a)**. It needs the run loop to wait on file
descriptors (A1), which dispatch sources need anyway.

**AD-6. Fonts.** Programs ask for fonts by PostScript or family name
(`Helvetica`, `Menlo`, `.AppleSystemUIFont` through `systemFontOfSize:`).
Quasar asks fontconfig, with a mapping table for Apple's names to
generic families (system UI font → `sans-serif`, `Menlo` and `Monaco` →
`monospace`, `Times` → `serif`) and documents it. Metrics differ from
macOS's, so text measures differently; tests check Quasar's own
consistency (a line measured equals the line drawn), not macOS's
numbers. More fonts in the image (for example `fonts-noto-core`,
covering more scripts) is owner decision AO-2.

**AD-7. Coordinates and window placement under Wayland.** AppKit uses
a bottom-left origin and global screen coordinates; programs place
windows (`setFrameOrigin:`, `center`, `cascadeTopLeftFromPoint:`) and
read their positions. Wayland does not let clients place windows or
learn where they are.
- Quasar keeps each window's frame as the program set it and reports
  it back (so a program's arithmetic stays consistent), and lets the
  compositor place the window. Sizes are honoured.
- `NSScreen` frames come from GDK's monitors, arranged left to right in
  GDK's order, with the main screen at the origin.
- Window levels (`NSFloatingWindowLevel`, ...), mouse warping and
  `windowNumberAtPoint:` follow what the compositor allows: levels are
  kept but not enforced unless a Wayland protocol labwc offers can
  express them; the record lists what was possible.

This is a documented difference from macOS, recorded in the report.

**AD-8. The main menu.** macOS shows the active application's menu bar
at the top of the screen; QuasarOS's panel has no global menu, and
labwc offers no global-menu protocol.
- (a) A menu bar drawn by Quasar at the top of each main window's
  content area (above the content view, which is shortened by its
  height), as on Linux toolkits. Key equivalents work from any window.
- (b) A global menu exported over D-Bus (the `com.canonical.dbusmenu`
  protocol) and shown by a new panel applet: closer to macOS, but needs
  desktop work outside the emulator, and a session without the applet
  shows no menu at all.
- (c) A single menu button in each window's content.

Recommendation: **(a)** for A6; (b) is owner decision AO-4, to be done
later with the desktop if wanted.

**AD-9. The Command key.** Programs check
`NSEventModifierFlagCommand` for shortcuts (⌘C, ⌘Q). PC keyboards have
Ctrl, Alt and Super; QuasarOS's compositor uses Super for its own
shortcuts (DESKTOP.md).
- (a) Ctrl reports Command and Alt reports Option; Control cannot be
  typed. ⌘C is Ctrl+C, as Linux users expect, but programs that use
  Control shortcuts (Emacs-style text bindings in `NSTextView`,
  ⌃-click) lose them.
- (b) Super reports Command, Ctrl reports Control, Alt reports Option:
  faithful, but Super shortcuts conflict with the compositor's.
- (c) (a) by default, with a configuration key to choose (b).

Recommendation: **(c)**, decided by the owner as AO-1, since it is what
every user meets first.

**AD-10. Tests without a display.** Most of AppKit (views, drawing,
layout, controls, the responder chain, text) does not need a window
system.
- An **offscreen backend** in `cocoa/`: windows draw into cairo image
  surfaces; events come from a test script (`QUASAR_APPKIT_SCRIPT`, a
  file of lines like `click 40 30`, `key cmd+s`, `type hello`,
  `resize 400 300`, `snapshot name`) read only when that variable is
  set. Snapshots are written as PNG and compared by a NovaC checker with
  expected images (exact, or within a stated tolerance where
  antialiasing makes edges vary). `make test` uses it.
- The **GTK backend** is tested in the package build's test environment
  under headless labwc (as `desktop/tests/windows.sh` does), and in the
  image test in QEMU with screen dumps and both themes.
- Expected images are Quasar's own, reviewed by eye once when created;
  they show that output does not change, not that it equals macOS's.

The test script is a test interface of the offscreen backend only; it
is documented as such and is not a placeholder for anything.

**AD-11. Interface files (nibs).** Applications load their windows and
menus from compiled `.nib` files. Xcode writes them in a binary format
of its own ("NIBArchive", category B: undocumented) and, with
`ibtool`'s older options, as keyed archives (`NSKeyedArchiver`, which
Quasar reads, F4d). The keys AppKit classes use inside them are not
documented. Neither format can be produced here without Xcode, and
reading nibs from distributed applications to learn the format raises
license questions. Options and the source of test material are owner
decision AO-3; until then A9 is planned, not started, and applications
whose `Info.plist` names `NSMainNibFile` stop with an error saying nib
loading is not available (status 5 at the point of loading, with the
file's name).

*Decided (AO-3, 2026-12-28):* nib loading is pursued, learned from the
compiled nibs of open-source macOS applications whose licences allow
study. The rules that follow from it:
- Material: compiled nibs from released builds of open-source
  applications (MIT, BSD, Apache-2.0, MPL-2.0, GPL and LGPL licences),
  each with its interface source (`.xib` or `.storyboard`) public in
  the same project, so a nib can be checked against what it was compiled
  from. Every file is listed in `tests/appkit/nibs/SOURCES.md` with the
  application, version, download URL, SHA-256, licence and the licence's
  terms for redistribution; a file whose licence does not allow
  redistribution is studied and tested where it is fetched, never
  committed. No nib from a proprietary application, Xcode, Apple's SDKs
  or Apple's own applications, and no Apple framework's nibs.
- Not read: Apple's code, Xcode's or `ibtool`'s binaries, and other
  implementations of AppKit or of nib loading (GNUstep, Cocotron,
  Darling and the like), as for every milestone. A third-party
  description of the format that is read is listed in `SOURCES.md` with
  its licence, and what Quasar takes from it is noted where it is used.
- Behaviour that the files cannot show (the order of `awakeFromNib`,
  outlet setting through accessors or instance variables, top-level
  object ownership) comes from Apple's documentation of `NSNib`,
  `NSBundle`'s AppKit additions and the Resource Programming Guide.
- What the studied files do not use is not guessed: a class or key
  Quasar cannot read is logged with its name, and loading fails as
  `loadNibNamed:` documents, not with a half-built interface.

**AD-12. Class layouts and subclassing.** Programs subclass `NSView`,
`NSWindow`, `NSApplication`, `NSDocument`, controls and cells, and
override drawing, event and layout methods. As in Foundation, Quasar's
classes have their own instance layouts (non-fragile instance variables
make that possible for subclasses), and Quasar's code calls every
overridable method by message send, never directly, so overrides are
reached. Each milestone's tests include a guest subclass overriding the
methods that milestone dispatches.

**AD-13. How nibs are decoded (A9c).** Each class decodes itself from a
coder, as on macOS, so a program's own classes in a nib (class swappers,
custom objects and views) decode through their `initWithCoder:` and
`[super initWithCoder:]`. Options:
1. *One coder over A9b's graph* for both containers: `_QuasarNibDecoder`,
   a subclass of `NSCoder` (`allowsKeyedCoding` YES) that answers the
   keyed decoding methods from the graph, makes each object once (+alloc,
   remembered before `-initWithCoder:` so references back to it get it,
   as F4d does), and notes the keys each object's decoding asked for.
2. `NSKeyedUnarchiver` for keyed nibs and a second coder for NIBArchive:
   two decoders whose behaviour would have to be kept equal.
3. NIBArchive converted to a keyed archive and both read by
   `NSKeyedUnarchiver`: a conversion in every load, and the unarchiver
   would need the nib's rules (placeholders, class swappers, the key
   check below) added.

*Decided: 1.* The key check follows AD-11: after an object's
`initWithCoder:` returns, every key of its entry must have been asked for
(`decode...ForKey:` or `containsValueForKey:`) or be in Quasar's list of
keys read and not applied for its class (each listed in NIBS.md with
why: Interface Builder's own records, accessibility, features §2 leaves
out that do not change what is shown); any other key is logged with its
class and the load fails. A class Quasar does not have is logged and
fails the load. The coder is private; programs see an `NSCoder`.
Geometry (`decodePointForKey:`, `decodeSizeForKey:`, `decodeRectForKey:`)
is stored as strings (`"{{x, y}, {w, h}}"`) in both containers and is
added to `NSCoder` for every coder, with the `encode...` forms in
`NSKeyedArchiver`. Cells Quasar's controls do not keep as objects
(`NSPopUpButtonCell`, `NSSliderCell`, `NSStepperCell`, `NSSegmentedCell`,
`NSImageCell`, `NSTableHeaderCell`) and the nibs' helper entries
(`NSStackViewContainer`, `_NSCornerView`, `NSTextViewSharedData`) are
read by the object that owns them, through the coder's nested reading,
not made as objects.

**AD-14. How bindings are made (A11).** Cocoa bindings
(`bind:toObject:withKeyPath:options:`, the `NSNibBindingConnector`s of
nibs) keep a property of one object in step with a key path of another.
Options:
1. *Over key-value observing, on `NSObject`*: each binding is an
   observer object (`_QuasarBinding`) registered with F6b's
   `addObserver:forKeyPath:options:context:` on the observed object and
   kept in an association of the bound object, keyed by the binding's
   name; when the observed value changes it sets the bound object (what
   it sets depends on the binding's name and the bound object's class:
   a control's value, `hidden`, `enabled` ...; any other name is
   NSObject's default, `setValue:forKey:`). The controls tell the
   binding when the user changed them (a control's action, the end of
   editing) and it sets the model with `setValue:forKeyPath:`.
2. *A binder class per AppKit class*, each overriding `bind:` with its
   own observation: closer to how Apple describes the bindings of each
   class, but the observation, options and placeholders would be
   repeated in every class.
3. *Bindings made once by the nib loader*: the values copied at load
   and never again. Not bindings: a change in the model would not show.

*Decided: 1*, with one table (bindings.nc) of what each binding sets.
The controllers (`NSUserDefaultsController`, `NSObjectController`,
`NSArrayController`, A11b and A11c) are ordinary key-value coding and
observing compliant objects that bindings observe like any other; their
selection answers the markers (`NSNoSelectionMarker` ...) that the
binding options' placeholders replace. A binding Quasar does not
provide is refused by name when a nib is loaded (AD-11), and a program
that calls `bind:` with it gets NSObject's default.

**AD-15. What comes after A11 (A12).** With A1–A11 done, 24 of the 52
studied nibs load; most of the others stop first at a class of their
application (`CDListView`, `VLCHUDSegmentedCell` ...), which only the
application's program can give, so the first refusal hides what the
nib needs of AppKit itself. A12a's loading with stand-ins (an empty
subclass, of the base class the nib records, for each application
class; never for a class of AppKit; NIBS.md §17) shows it: 28 nibs load
so, and the others stop at (the number of nibs whose first remaining
stop it is, and those it stops later): `NSSearchField` 4 (and 1),
subclasses of `NSSegmentedCell` and `NSSliderCell` 4 (Quasar's cells
of those controls are not classes a program can subclass), baseline
constraints 3 (and 4), `NSMatrix` 3 (and 1), `NSTokenField` 2,
`WebView` 2 (WebKit), and once each `NSToolbar`, `NSFontManager`,
`NSTableViewStyle`, a help anchor, an `NSButtonFlags` bit and a formatter
of the 10.0 behaviour. Options for A12:
1. *The standard classes the studied nibs need, by the nibs they reach*:
   baseline constraints and `NSTableViewStyle`, `NSSearchField`,
   `NSMatrix` and `NSTokenField`; measured by loading with stand-ins.
2. *The rest of §2's classes, whether the material uses them or not*:
   breadth, with nothing in the material to check the decoding against.
3. *Cell subclasses first*: `NSSegmentedCell` and `NSSliderCell` (and
   the other cells) as classes programs subclass, the controls drawing
   through them. It reworks A6's controls, and the 4 nibs it reaches are
   VLC's own drawing (HUD cells) that only VLC's program has.

*Decided: 1.* A12 adds what reaches most nibs and is AppKit's own;
cell subclasses (3), `NSToolbar`, `NSFontManager`, help anchors,
formatters of the 10.0 behaviour and the `NSButtonFlags` bit stay
planned (§7's A12 records), and `WebView` belongs to WebKit, which
Quasar does not provide. Loading with stand-ins is a measure of what
Quasar decodes; a nib loaded so is not an application's interface (its
application classes have none of the application's behaviour).

**AD-16. What comes after A12 (A13).** After A12, 28 of the 52 studied
nibs load and 34 with stand-ins. A12e's survey, checked against the
`.xib` sources (AD-11's material), found two defects in A9's decoding
besides the classes still missing. (a) `formatterBehavior`: the `.xib`
sources record `formatterBehavior="10_0"` where the nibs archive 1000
(Cyberduck's `Bookmark`, VLC's `ConvertAndSave` and
`SimplePreferences`: 10 formatters) and `custom10_4` or `default10_4`
where they archive 1040 (VLC's `Open`, `SyncTracks`, `VideoEffects`: 18).
Apple's documentation names the cases (`NSNumberFormatterBehavior10_0`,
"as it existed prior to macOS 10.4", and `Behavior10_4`) without their
numbers; the material shows which is which. A9 took 1000 for the 10.4
behaviour: it applies a 10.0 formatter's `NS.attributes` as 10.4
settings and refuses the 10.4 formatters, naming them "10.0" (A12e's
record repeats the misnaming). (b) A cell's `NSFormatter` is decoded and
dropped: Quasar's cells have no `formatter` (FRAMEWORKS.md §7e), so a
text field cell whose `NSContents` is the number its formatter shows
(`Open`'s 0 and 0, `SimplePreferences`' 5, 100 and 50, each with a
formatter) fails as "neither a string nor an image". Then, as in AD-15,
subclasses of `NSSliderCell` and `NSSegmentedCell` stop 6 nibs (VLC's HUD
cells), because Quasar's slider and segmented control keep an
`NSActionCell` and read their cell's entry themselves (AD-13), so there
is no class to subclass. Options for A13:
1. *Correct the formatters, give cells their formatter, then make the
   slider and segmented cells classes*: the defects first, then `NSCell`'s
   `formatter` (display through `stringForObjectValue:`, the edited
   string through `getObjectValue:forString:errorDescription:`, a failure
   through the delegate's `control:didFailToFormatString:errorDescription:`),
   then `NSSliderCell` and `NSSegmentedCell` as `NSActionCell` subclasses
   holding their control's state, asked by message send (AD-12), so the
   applications' subclasses can be stood in and a program's overrides of
   their state methods are reached.
2. *`NSComboBox` and `NSToolbar`*: one nib each (`StreamOutput`,
   `LogMessageWindow`), both outside §2.
3. *The 10.0 behaviour itself* (format strings such as `#,##0.###`, the
   `NS.*` keys): the three nibs with 10.0 formatters, for a behaviour
   Apple's documentation calls the one before macOS 10.4.
4. `NSFontManager`, help anchors, WebKit's `WebView`: outside §2 or a web
   engine; left out as in AD-15.

*Recommended and planned: 1* (A12e's recommendation, which the owner
asked to plan). The defects come first because they make Quasar decode
material wrongly, not only refuse it: after A13a a 10.0 formatter is
refused by its right name (3 stays planned), and the 18 10.4 formatters
are applied. A cell's formatter is §2's (`NSCell`) and needed by every
text field with a number formatter. The cell classes reach the most
nibs of what is left; drawing through the cells (`drawWithFrame:inView:`
and the rest, A6's "not done") stays planned, so a subclass overriding
drawing is not reached and that is recorded with A13c. How many nibs
each part reaches is measured as it lands, not promised here: the nibs
these parts unblock may stop next at something else.

**AD-17. What comes after A13 (A14).** After A13, 28 of the 52 studied
nibs load and 39 with stand-ins. A13d's survey lists what stops the 13
others with stand-ins: 10.0 formatters 3 (Cyberduck's `Bookmark`, VLC's
`ConvertAndSave`, `SimplePreferences`), subclasses of `NSPopUpButtonCell`
2 (VLC's `AudioEffects`, `VideoEffects`: seven pop-ups with
`VLCHUDPopUpButtonCell`), `WebView` 2, and once each `NSToolbar`,
`NSComboBox`, `NSFontManager`, a help anchor, a binding that needs the
real File's Owner, an `NSButtonFlags` bit. Two facts bear on the
choice. Apple documents `NSPopUpButtonCell` as a subclass of
`NSMenuItemCell`, itself an `NSButtonCell` subclass; Quasar has neither
(A9c3 reads the pop-up's cell into the button, A6c's pop-up has an
`NSButtonCell`). And the 10.0 formatters' `.xib` sources record their
settings under the formatter's documented property names
(`positiveFormat="0%"`, `negativeFormat="-0%"`,
`hasThousandSeparators`, `thousandSeparator`, `localizesFormat`,
`minimum`, `maximum`, `attributedStringForZero`), which the nibs archive
as `NS.positiveformat`, `NS.negativeformat`, `NS.hasthousands`,
`NS.thousand`, `NS.decimal`, `NS.localized`, `NS.min`, `NS.max`,
`NS.zero`, `NS.nil`, `NS.nan`: the material shows which key is which
property. Options for A14:
1. *The pop-up button cell, then the 10.0 behaviour*: `NSMenuItemCell`
   and `NSPopUpButtonCell` as classes holding the pop-up's state (its
   menu, pull-down, selection, preferred edge, arrow position), asked by
   message as A13c did for the slider and segmented cells, decoded as
   objects so the applications' subclasses are stood in; then
   `NSNumberFormatter`'s 10.0 behaviour (Foundation, F7b): the
   `formatterBehavior` setting, the 10.0 format strings and the
   properties above, decoded from the `NS.*` keys and checked against
   the `.xib` sources, the parts Apple's documentation does not settle
   refused by name.
2. *`NSComboBox` and `NSToolbar`*: one nib each (`StreamOutput`,
   `LogMessageWindow`); `NSToolbar` is a window part of its own (items,
   delegate, customization) and outside §2.
3. *The 10.0 behaviour alone*: the formatters first (3 nibs), the pop-up
   cell later.
4. `NSFontManager`, help anchors, WebKit's `WebView`, the binding that
   needs File's Owner, Breakpad's button bit: outside §2, a web engine,
   the application's own object, or one nib for a bit the `.xib` does not
   explain; left out as in AD-15 and AD-16.

*Recommended and planned: 1* (A13d's recommendation). The pop-up cell
is the same change A13c made, with a known pattern and two nibs; the
10.0 behaviour reaches three, but it is new Foundation behaviour whose
format syntax must come from Apple's documentation (what `%` means in a
10.0 format is one question: VLC's `0%` formatters have maximums of 100
and 200, which suggests a literal sign, but the material is evidence of
use, not of meaning), so it comes second and refuses by name what the
documentation leaves open. How many nibs each part reaches is measured
as it lands.

## 4. Milestones

In order; each ends with code, SDK headers for exactly what it
implements, tests (including negative ones), the docs updated, a commit
and a push. Test programs are built with clang and ld64.lld for macOS
10.13, 11 and 14, with and without chained fixups, at -O0 and -O2,
under ARC, in a new `tests/appkit/` suite, and run with the offscreen
backend (AD-10). Each milestone also runs a set of mutants (deliberate
bugs in its modules) that the tests must catch, and its programs under
the leak check FOUNDATION.md F1e introduced.

| Milestone | Content | Tests that prove it |
|---|---|---|
| A1 Waiting on descriptors | The run loop waits with `poll` on its wake-up descriptor (an `eventfd`) and on registered descriptors, with the timer deadline as the time limit; `CFFileDescriptor` (callbacks, enabling and disabling, invalidation); observers seeing the wait and the wake (they existed, F5b); dispatch read and write sources on file descriptors (`DISPATCH_SOURCE_TYPE_READ`, `WRITE`), cancel handlers. | `test_frameworks` and a `tests/foundation` program: a pipe written by another thread wakes the run loop within its timer's deadline; observers called in macOS's documented order around timers and sources; a closed descriptor and an invalid one (refused, not a hang); dispatch sources reading a pipe to its end; the existing run-loop, timer and dispatch tests unchanged; the stability runs over them. |
| A2 Drawing | AD-2 prototype and decision, then `CGPath` and the drawing state over cairo, loaded per AD-4: paths, strokes, fill rules, clipping, colours and colour spaces, gradients, images (`CGImage`, ImageIO's PNG and JPEG through cairo and libjpeg or gdk-pixbuf), blend modes, shadows, transparency layers; `CGBitmapContextCreateImage`. | Pixel tests: each operation drawn into a bitmap context and compared with an expected image (exact for axis-aligned shapes without antialiasing, within a tolerance otherwise); PNG written and read back equal; JPEG decoded within a tolerance; damaged PNG and JPEG files refused with `NULL`, not crashed on (and in VALIDATION.md's robustness runs); the existing CoreGraphics tests pass unchanged with antialiasing off; cairo missing gives the documented error. |
| A3 Text | CoreText's subset over Pango, HarfBuzz and fontconfig, with AD-6's name mapping: fonts, descriptors, metrics, lines and runs, framesetters; `NSFont`, `NSFontDescriptor`, `NSParagraphStyle`, the attribute keys; `NSString` and `NSAttributedString` drawing and measuring. | Lines shaped and measured: widths add up, a line drawn covers its measured bounds; wrapping at word boundaries and at a width; combining marks and right-to-left text (Hebrew, Arabic) shaped in order; a font name that does not exist falls back as documented; the system font sizes; text drawn into a bitmap compared with expected images. |
| A4 Application core (offscreen) | `NSApplication` and `NSApplicationMain` (principal class, delegate, launching notifications, `run`, `stop:`, `terminate:` with `applicationShouldTerminate:`), the responder chain, `NSEvent`, `NSWindow` and `NSView` as §2 lists them, `NSGraphicsContext`, `NSColor`, `NSBezierPath`, `NSImage`, `NSAffineTransform`, `NSScreen`, `NSCursor`, `NSAppearance`; the offscreen backend and its script (AD-10). | Programs subclassing `NSView`: drawing order of subviews, flipped and unflipped views, bounds rotation and scaling, coordinate conversion between views and windows, `setNeedsDisplayInRect:` redrawing only what is dirty, hit testing, mouse down/dragged/up and key events reaching the right responder, `acceptsFirstResponder`, tracking areas' entered and exited events, the run loop modes during event tracking, `terminate:` cancelled and allowed; a window snapshot compared with an expected image; negative: `nextEventMatchingMask:` off the main thread raises as documented, drawing outside `drawRect:` without a focused context logs and does nothing. |
| A5 The window system | AD-3's GTK backend, loaded per AD-4, with AD-5's event loop and AD-7's coordinates: windows, sizes, scale factors, closing and minimizing, full screen, keyboard (xkbcommon to virtual key codes and characters, dead keys, input methods), pointer and scroll (precise and wheel), cursors, `NSPasteboard` (strings, PNG and TIFF, file URLs) over GDK's clipboard, `NSScreen` from monitors, the appearance from the session's theme (DESKTOP.md DD-6). | Under headless labwc in the package build's tests: a window appears in the compositor's list with its title and app ID, takes keys and clicks sent through the compositor (`wtype`, or a test client), resizes and redraws; text copied by one Quasar program is pasted by another and by a GTK program; a screen dump of the window compared with the offscreen backend's snapshot of the same program; no display (`WAYLAND_DISPLAY` unset) gives the documented error and status, not a crash. |
| A6 Controls and menus | §2's controls, target and action, the field editor, the key view loop, focus rings, `NSMenu` and `NSMenuItem`, key equivalents, menu validation, context menus, AD-8's in-window menu bar, AD-9's Command mapping. All controls drawn in the QuasarOS look in light and dark. | Each control driven by script: clicks, keys and the space bar toggling buttons, radio groups, sliders by drag and keys, pop-up menus choosing items, text fields editing, selecting, cutting and pasting and ending with Return and Tab; actions sent to the first responder that answers; disabled controls and menu items refusing input; key equivalents found in the menu and in the window; snapshots of every control in both appearances. |
| A7 Containers, layout and text views | §2's scroll views, tables and outlines, split, tab and stack views, Auto Layout with a solver in NovaC, view and window controllers, `NSTextView` with TextKit 1. | A table of 10,000 rows scrolling and drawing only visible rows, sorting by clicked column, selection by keys and clicks; outline expansion; constraints solved to the expected frames, priorities breaking ties, unsatisfiable sets logged and broken as documented; a text view editing, wrapping, scrolling to the caret, undoing and redoing through the window's undo manager; snapshots. |
| A8 Panels, sheets and documents | `NSAlert`, sheets, modal sessions, `NSOpenPanel` and `NSSavePanel` (GTK's file dialog; with the offscreen backend, a scripted answer), `NSDocument` and `NSDocumentController` (new, open, save, save as, revert, the dirty state, closing with unsaved changes), frame autosave, `NSWorkspace` (opening files and URLs with the host's handlers through GIO), drag and drop. | A document-based sample: create, edit, save, close with the "save changes" sheet answered each way, reopen and find the content; panels returning chosen paths; modal loops ending with each response; a drag from one view to another delivering the data; `openURL:` of a file handled by the host's handler (checked with a test handler). |
| A9 Interface files | AO-3 decided (AD-11): (A9a) the material, chosen, fetched and listed with its licences, and Quasar's notes on the format written from it; (A9b) the two containers, keyed archives (F4d) and the binary NIBArchive format, read into one object graph, with bounds checks; (A9c, AD-13) `NSCoding` decoding for §2's classes as the nibs encode them, in five parts: (A9c1) the coder, the nib's own entries (`NSIBObjectData`, custom objects and placeholders: File's Owner, First Responder, the application; class swappers, custom views and resources, connectors kept for A9d), Foundation's values, the key check; (A9c2) views, colours, fonts, images, cells and controls; (A9c3) windows from their templates, menus, tab views; (A9c4) scroll views, tables and outlines, text views, split and stack views, constraints; (A9c5) every studied nib decoded and compared with its `.xib`, the nibs that use classes outside §2 refused with the class named, damaged graphs refused, mutants, docs; (A9d) loading: `NSNib`, `loadNibNamed:owner:topLevelObjects:`, outlet and action connections, `awakeFromNib`, `NSMainNibFile` and the main menu in `NSApplicationMain`, localized nibs in `.lproj`, storyboards' compiled form if the material has them; (A9e) tests, mutants, docs, the record. | Each studied nib loaded and its objects, frames, titles, connections and menus compared with its `.xib` source; the applications whose code Quasar can otherwise run started from their own nibs offscreen and snapshotted; nibs built into `tests/appkit` programs from Quasar's own test material; damaged nibs (truncated, bad counts and offsets, cycles, wrong types, unknown classes) refused with the documented failure, in VALIDATION.md's robustness runs; the status-5 refusal replaced by loading, and kept for a bundle whose nib is missing. |
| A10 Validation | SDK headers and samples for A1–A8; COMPATIBILITY_REPORT.md and API_COMPATIBILITY_MATRIX.md updated with each class's status and test; an AppKit `.app` in the image test, started from the launcher, driven by keys and clicks through the compositor, checked by screen dumps in both themes; VALIDATION.md's stability and robustness runs over the new programs and image files. | The SDK builds and runs the samples; the image test passes; the report lists every class of §2 as working, partial (with what is missing) or missing, each with its test. |
| A11 Cocoa bindings | AD-14: (A11a) `NSKeyValueBindingCreation` on `NSObject` (bind, unbind, the binding's info, exposed bindings), the bindings of the controls (`value`, `hidden`, `enabled`, `editable`, `title`, `toolTip`, `maxValue`, `minValue`) with their options (placeholders, value transformers, continuous updates, immediate validation, conditionally set editable and enabled), `NSValueTransformer` and its named transformers, key-value validation, the markers, `NSNibBindingConnector` in nibs; (A11b) `NSUserDefaultsController` (`values`, initial values, applying immediately or on `save:`, `revert:`) and its nib decoding; (A11c) `NSObjectController` and `NSArrayController` (content, `contentArray`, `arrangedObjects`, the selection with its markers, `selectionIndexes`, adding and removing, sorting and filtering) with their nib decoding, the tables' `content` and `selectionIndexes` bindings and the cell views' `objectValue`; (A11d) the material surveyed again, mutants, docs, the record. | Programs binding controls to models through the SDK, driven by scripts (model to view, view to model, placeholders, transformers, validation, unbinding, the exceptions); the unit tests' nibs with bindings (made in the nib's order after their previous connector) and with every refusal (a binding, an option or a transformer Quasar does not have, a binding to no owner); the studied nibs that bind loaded and their bound controls checked against an owner (Sparkle's `SUStatus.nib`); mutants. |
| A12 The studied nibs' remaining classes | AD-15: (A12a) loading with stand-ins (`nibobjects --stand-ins`, the nib suite) and this plan; (A12b) baseline constraints (`NSLayoutAttributeFirstBaseline`, `LastBaseline`) in the solver with the views' baseline offsets, `NSTableView`'s `style` (`NSTableViewStyle`); (A12c) `NSSearchField` and `NSSearchFieldCell` (search and cancel buttons, placeholder, sending the search string immediately or whole, recent searches), its delegate, the `predicate` binding; (A12d) `NSMatrix` (radio, list, highlight and track modes, cells, selection, target and action) and `NSTokenField` (tokens from the tokenizing characters, the object value an array, the delegate's represented objects and display strings); each with nib decoding; (A12e) the material surveyed again, mutants, docs, the record. | Programs driving each class by script (clicks, keys, the field editor) with snapshots in both appearances; solved frames for baseline constraints against text of several fonts; the unit tests' nibs with each class and its refusals; the studied nibs reached loaded with stand-ins (expected/standins*.txt) and, where nothing else stops them, loaded as they are; mutants. |
| A13 Formatters and the slider and segmented cells | AD-16: (A13a) `formatterBehavior` decoded by the material's evidence (1040, the 10.4 behaviour: `NS.attributes` applied; 1000, the 10.0 behaviour: refused by that name), the A9 decoding, its tests and NIBS.md corrected; (A13b) `NSCell`'s `formatter` (`setFormatter:` converting the current value as documented; the displayed string from `stringForObjectValue:`; the edited string converted by `getObjectValue:forString:errorDescription:` when the editing ends, a failure going to the delegate's `control:didFailToFormatString:errorDescription:`: YES keeps the string as the value, NO keeps the editing with the old value, Quasar's choice where Apple's documentation stops), `NSControl`'s `formatter`, text field cells' `NSFormatter` applied and `NSContents` that is a number taken as the value; (A13c) `NSSliderCell` and `NSSegmentedCell` as `NSActionCell` subclasses holding the slider's and segmented control's state, the controls asking them by message send, decoded as objects (no longer read by their control), the applications' subclasses stood in; a guest subclass overriding their state methods; (A13d) the material surveyed again, mutants, docs, the record. | `test_nibcoder`'s formatter nibs with both behaviours (1040 applied, 1000 refused by name) and a cell with a number and a formatter; a program with text fields whose formatters show numbers, edited by script (a valid string, an invalid one the delegate accepts and one it rejects), snapshots in both appearances; `controls.m` and `fields.m` unchanged with the new cell classes, plus a guest `NSSliderCell` and `NSSegmentedCell` subclass whose overrides are reached; the studied nibs (expected/*-material.txt) with each change explained; mutants. |
| A14 The pop-up button cell and the 10.0 formatters | AD-17: (A14a) `NSMenuItemCell` (an `NSButtonCell` subclass with its `menuItem`) and `NSPopUpButtonCell` (an `NSMenuItemCell` subclass) as classes holding the pop-up's state (menu, `pullsDown`, the selection, `preferredEdge`, `arrowPosition`, `autoenablesItems`), `NSPopUpButton`'s accessors and its tracking and drawing asking the cell by message, +cellClass, decoded as objects (A9c3's owned entry and its pop-up item targets updated), the applications' subclasses stood in; (A14b) `NSNumberFormatter`'s 10.0 behaviour (`formatterBehavior`, `format`, `positiveFormat`/`negativeFormat` in the 10.0 syntax, `hasThousandSeparators`, `thousandSeparator`, `decimalSeparator`, `localizesFormat`, `minimum`, `maximum`, the attributed strings for zero, nil and not-a-number), from Apple's documentation, decoded from the `NS.*` keys and checked against the `.xib` sources, what the documentation leaves open refused by name; (A14c) the material surveyed again, mutants, docs, the record. | `menus.m` unchanged with the new cell class, plus a program with a guest `NSPopUpButtonCell` subclass whose overrides are reached (selection, the menu) by script; `test_nibcoder`'s pop-up nibs decoded as objects, a pop-up with another cell class refused; Foundation tests of the 10.0 behaviour (format strings, separators, limits, zero/nil/NaN strings, a value converted both ways) and its refusals; `test_nibcoder`'s 10.0 formatters applied, compared with the `.xib` values of the material's formatters; the studied nibs (expected/*-material.txt) with each change explained; mutants. |

## 5. Owner decisions

- **AO-1. The Command key** (AD-9): Ctrl as Command by default with a
  configuration key for Super as Command, or another choice.
- **AO-2. Fonts in the image** (AD-6): whether to add font packages
  (for example `fonts-noto-core` and `fonts-noto-mono`) for wider script
  coverage and closer metrics to the fonts programs ask for. They add
  size to the image and are not needed to start.
- **AO-3. Interface files** (AD-11): whether nib loading is pursued, and
  from which material: keyed-archive nibs written by Quasar's own tool
  from documented structures only, nibs from applications whose licenses
  allow study, or none (programs must build their interfaces in code).
  **Decided 2026-12-28: nibs from open-source applications whose
  licences allow study**, with the rules in AD-11; A9 follows it.
- **AO-4. A global menu** (AD-8 (b)): whether the desktop gets a global
  menu applet later.
- **AO-5. Input methods**: the image has no input-method framework.
  A5 supports whatever GTK's `GtkIMContext` offers (simple compose and
  dead keys without one). Adding IBus or Fcitx is a desktop decision.

## 6. Risks and limits

- **Scale.** AppKit is the largest framework programs use: hundreds of
  classes and thousands of methods. The plan's scope (§2) is the common
  subset; real applications also call private methods, rely on
  undocumented ordering of delegate calls and drawing, and link
  frameworks outside this plan (QuartzCore animations, CoreServices,
  Security, WebKit). Each milestone's record will list what was left out.
- **No reference.** Without a Mac, behaviour is checked against Apple's
  documentation only. Where it is silent (event ordering, exact layout
  of text, control metrics), Quasar makes a choice and records it, as
  FOUNDATION.md OW-1 did.
- **Look and metrics.** Controls are drawn in QuasarOS's look with its
  own sizes; programs that hard-code macOS control sizes or pixel
  positions will look wrong, and text measures differently (AD-6).
- **Wayland limits** (AD-7): window positions, global coordinates,
  levels and warping cannot all follow macOS.
- **Performance.** Drawing is in software (cairo image surfaces); large
  windows redrawn in full every frame would be slow. `setNeedsDisplay`
  regions are kept and only dirty areas redrawn; GPU drawing is not
  planned.
- **Threads.** AppKit and GTK are main-thread-only. Programs that touch
  views from other threads misbehave on macOS too; Quasar does not make
  that safe, but checks the common cases (A4's negative tests).
- **Licensing.** GTK, GLib, cairo, Pango and HarfBuzz are LGPL or MIT
  and dynamically loaded (AD-4); nothing from them is copied into
  Quasar. NovaC's own license question (LANGUAGE_DECISIONS.md §2)
  applies to AppKit as to the rest of Quasar.
- **Swift, C++ and arm64** remain unsolved and decide more applications
  than AppKit's completeness does (COMPATIBILITY_REPORT.md §6).

## 7. Progress

**A1, waiting on descriptors (2026-12-25).**
- The run loop (`libraries/cf/runloop.nc`) no longer waits on a
  condition variable. Each run loop has an eventfd (in the 64 bytes the
  condition variable used); `CFRunLoopWakeUp`, `CFRunLoopStop`, the main
  queue and the other wake-ups write it. A wait is `ppoll` on the eventfd
  and on the descriptors of the `CFFileDescriptor` sources in the
  running mode with callbacks enabled, until the next timer or the time
  limit (nanoseconds, as before). The eventfd is emptied, with the lock
  held, just before polling, after the pending checks, so no wake-up is
  lost and none is counted twice. Each pass also polls the descriptors
  without waiting, so a run loop that is kept busy and never waits still
  sees them.
- `CFFileDescriptor` (9 functions, `CFFileDescriptor.h`): as
  FRAMEWORKS.md §3 describes. A ready descriptor's enabled callback types
  are disabled and recorded, its source is signalled, and the source's
  perform calls the callout with the types that fired since the last
  callout. Read readiness includes the end of the input and errors
  (POLLIN, POLLHUP, POLLERR); write readiness POLLOUT, POLLHUP, POLLERR.
  Enabling callbacks wakes the run loops that have one of the object's
  sources. Invalidation takes the object's sources out of every run loop
  and closes the descriptor when asked; a source made for it and in no
  run loop then is invalid too (`CFRunLoopSourceIsValid` checks the
  descriptor), and cannot be added.
- Dispatch read and write sources (`objc/gcd.nc`): `DISPATCH_SOURCE_TYPE_READ`
  and `_WRITE` (two data symbols), polled by one I/O thread started with
  the first such source, as `gcd.nc`'s header describes. The handle must
  be an open descriptor that fits in an int, and the mask 0; otherwise
  NULL, as for an unknown type. The handler runs with data 0 at the end of
  the input. `dispatch_source_get_handle` gives the descriptor.
- Quasar's choices: a new source per `CFFileDescriptorCreateRunLoopSource`;
  the write data is a pipe's free space and 1 for other descriptors; a
  descriptor closed while watched gives one warning and stops being
  watched (CFFileDescriptor: its callbacks are disabled; dispatch: the
  source leaves the I/O thread's list), instead of waking the run loop
  again and again.
- Limit: a thread's run loop is still not freed when the thread ends
  (F5b), so each thread that ever asked for its run loop now also keeps
  one descriptor (the eventfd) for the life of the process.
- Not done: macOS's `kqueue` (not provided to guests), signal, process,
  vnode, memory-pressure and data sources, dispatch I/O.
- Tests: `test_frameworks` 14 more checks (482): a callout only when
  enabled and ready, disabled after it, enabled-then-disabled, a stop
  returning at once from a 5-second wait, a wake-up given before a run
  waking exactly one wait (not a spin), invalidation closing the
  descriptor and removing the source, the refusals. `tests/foundation`
  `descriptors.m` in the five builds: context retained and released,
  two sources per object, data waiting but not enabled, one callout
  then silence until enabled again, a sleeping run loop woken by
  another thread's write long before its 10-second limit with the
  observers seeing the wait and the wake before the callout, callbacks
  enabled by another thread while the run loop waits, a run loop kept
  busy by a self-signalling source still seeing the descriptor, another
  mode neither calling nor waking early nor delivering stale readiness
  later, both types on `/dev/null` reported separately, a writable pipe,
  the end of the input, a descriptor closed behind the object's back
  (a warning, no spinning), a negative descriptor; dispatch sources
  reading "hello world" written in two parts and then the end, data
  left unread calling the handler again, the data as the bytes waiting,
  a suspended source silent until resumed, a write source's room, and
  the refusals (a closed descriptor, a mask, a handle past int, an
  unknown type). The program gave the same output in 20 runs in a row.
  It is in the stability runs (VALIDATION.md §5): 50 programs × 25 runs,
  none failed.
- Full `make test`: test_frameworks 482, cli 92, objc 246, foundation
  447 (every existing run-loop, timer, dispatch and thread program
  unchanged under the new wait), sdk 210; none failed.
- Mutants: 29, all caught (wake-ups not written, the eventfd not
  emptied, POLLIN or POLLOUT not asked for, types not disabled after
  firing, descriptors polled in other modes, the per-pass poll missing,
  a closed descriptor spinning, invalidation not closing or not removing
  sources, invalid sources added, stale fired types, enabling not
  waking, the end of input ignored, context retain and release, negative
  descriptors, sources shared, read sources acting as write sources, the
  open, mask and int checks, no event at the end of the input, no
  re-polling after a handler, the data for reads and writes, write
  sources polled for reading, the handle). The first run left two
  survivors: readiness seen in another mode was delivered later (now
  tested by reading the data before the right mode runs), and a source
  made for a descriptor but not in a run loop stayed valid after the
  descriptor was invalidated (fixed: `CFRunLoopSourceIsValid` checks the
  descriptor, and such a source cannot be added).
- Counts: CoreFoundation 425 symbols, libSystem 320, 1185 in all.
- Docs: FRAMEWORKS.md §3, SDK.md, COMPATIBILITY_REPORT.md §2b
  (libdispatch), API_COMPATIBILITY_MATRIX.md (the CoreFoundation row also
  said "no CFRunLoop", stale since F5b), and §1 of this plan, which had
  said `CFRunLoopObserver` was missing; it existed since F5b, so A1 did
  not add it.

**A2, drawing (2026-12-26; commits eb240d0, 86e2fcf, 8831db8 and the A2d
commit).**
- A2a, AD-2 decided (b): CoreGraphics draws with cairo
  (`graphics/cairo.nc`), opened with `dlopen` on first use
  (`QUASAR_CAIRO_LIBRARY` names another file); without it
  `CGBitmapContextCreate` returns NULL with a warning naming the package,
  and `quasar doctor` warns. Bitmaps in cairo's own layouts are drawn in
  place, others through a copy around each call.
- A2b: `CGPath`/`CGMutablePath` (33 symbols), `CGColor`, colour spaces
  and `CGGradient` (46), and the context's path, stroking, dashes, fill
  rules, clipping and gradients (FRAMEWORKS.md §6).
- A2c: `CGDataProvider` and `CGImage` (26 symbols),
  `CGBitmapContextCreateImage`, `CGContextDrawImage`, interpolation
  quality; ImageIO as a fifth framework (21 symbols, FRAMEWORKS.md §6a):
  PNG through cairo, JPEG through gdk-pixbuf (opened like cairo,
  `QUASAR_PIXBUF_LIBRARY`); damaged data gives NULL and
  `kCGImageStatusInvalidData`.
- A2d: blend modes (cairo's operators; `PlusDarker` refused), shadows
  (drawn through a surface the size of the context, blurred with three
  box blurs) and transparency layers, 6 symbols.
- Quasar's choices: a shape is clipped before it casts its shadow; the
  Porter-Duff modes that cairo treats as unbounded change the
  destination outside the shape within the clip; the blur is not
  macOS's exact falloff; antialiased edges are cairo's coverage.
  None of these was compared with macOS (no Apple system is used).
- Not done: `CGLayer` (planned), patterns, image masks, PDF contexts,
  `CGPathCreateCopyByStrokingPath`/`...ByDashingPath`, colour management,
  image formats other than PNG and JPEG.
- Tests: `tests/frameworks` `drawing`, `images`, `effects`, `no-cairo`
  and `images-nopixbuf` (each linked with `LC_DYLD_INFO` and with chained
  fixups), their expected output worked out by hand: exact pixels for
  axis-aligned shapes with antialiasing off, tolerances for antialiasing
  and JPEG (12 per component); PNG written and read back equal; damaged
  PNG and JPEG refused with NULL; cairo and gdk-pixbuf missing giving
  the documented warnings. The existing `graphics` program passes with
  antialiasing off, except one expected line: the half-transparent
  blend, one 8-bit step away (AD-2). `test_frameworks` 501, cli 94 (the
  doctor's drawing and images lines). VALIDATION.md's robustness runs
  read mutated PNG and JPEG files (`imagecheck`, 120 mutants, none
  failed); they also found a crash in `quasar inspect --symbols` on a
  symbol in section 0, older than A2 (fixed in the A2c commit, with a
  test in `tests/macho`).
- Not as §4 describes: A2's programs are C programs in
  `tests/frameworks`, built for macOS 11 at -O1, not the
  `tests/appkit` matrix (macOS 10.13, 11 and 14, -O0 and -O2, ARC),
  which starts with the first Objective-C AppKit milestone (A4); the
  leak check (FOUNDATION.md F1e) counts Objective-C and CF objects
  across rounds and was not run on them; memcheck of `imagecheck` needs
  valgrind, which the build system lacks (the suite reports SKIP).
- Mutants: 37 in the A2 modules (path, colour, image, ImageIO,
  gdk-pixbuf, bitmap). 34 caught, 5 of them only after the tests were
  extended: a negative winding, CMYK with black, an image that should
  not interpolate, the clip before the shadow, `ClearRect` under a
  shadow, a layer's own shadow. 2 equivalent (removing the colour clamp:
  cairo clamps too; the blend-mode check written another way).
  1 survived: removing the PNG reader's bounds check reads past the
  data, which only memcheck sees; the test output did not change.
- Counts: CoreGraphics 237 symbols, ImageIO 21, 1363 in all.
- Docs: FRAMEWORKS.md §1, §6, §6a, §8–10; SDK.md; VALIDATION.md §5; the
  matrix (CoreGraphics row, new ImageIO row); ARCHITECTURE.md;
  COMPATIBILITY_REPORT.md.

**A3, text (2026-12-26; the A3 commit).**
- Pango (with HarfBuzz and fontconfig behind it) is opened with `dlopen`
  on first use (`graphics/pango.nc`, `libpangocairo-1.0.so.0`, 1.44 or
  later; `QUASAR_PANGO_LIBRARY` names another file). Without it fonts
  and lines are NULL with one warning naming the package, and `quasar
  doctor` warns; with it the doctor prints Pango's version.
- CoreText as a sixth framework (93 symbols, FRAMEWORKS.md §6b):
  `CTFont` and `CTFontDescriptor` (`graphics/font.nc`, 45: AD-6's table
  from Apple's names to fontconfig families, metrics, glyphs, advances,
  paths not included); `CTLine` and `CTRun` (`line.nc`, 32: shaping,
  runs in visual order, bounds, caret offsets and hit testing, drawing
  into bitmap contexts with the text matrix and position, colour from
  the attribute or the context, kern, underline, strikethrough);
  `CTParagraphStyle` (`paragraph.nc`, 4: 18 specifiers); framesetters
  and frames (`frame.nc`, 12: wrapping per paragraph, alignment,
  indents, line heights and spacing, the fit to the path's box).
  `CFAttributedString`'s C functions (`objc/cfattr.nc`, 17) over
  F7c's class. CoreGraphics' text matrix, position and drawing mode
  (5; fill only, the others warn).
- AppKit (`cocoa/textkit.nc`, 35 symbols more): `NSFont` and
  `NSFontDescriptor` toll-free bridged with their CoreText types (the
  system fonts and their sizes, weights, symbolic traits; no descriptor
  matching),
  `NSParagraphStyle` and `NSMutableParagraphStyle` over
  `CTParagraphStyle`, a minimal `NSGraphicsContext` (a CGContext,
  flipped or not, the current context and its save stack; A4 completes
  it), `NSString` and `NSAttributedString` drawing at a point and in a
  rectangle and measuring (`sizeWithAttributes:`,
  `boundingRectWithSize:options:attributes:`), the attribute keys and
  the font weights.
- Quasar's choices: no Apple font is used or bundled (AD-6); metrics are
  the host fonts' (DejaVu here), so sizes differ from macOS; kern is
  Pango's letter spacing, between characters; the cap height is
  HarfBuzz's estimate for fonts without one; a space before a combining
  mark is given to Pango as a no-break space (below). None of these was
  compared with macOS.
- Found by the random-text test: Pango 1.56.3 aborts the process (an
  assertion in `process_line`) when it wraps a space followed by a
  combining mark at a width of about 2 points or less. Reproduced
  outside Quasar with Pango alone and minimized to five characters;
  12,000 random layouts crashed 14 times, every time on that pair, and
  none after the substitution. Not reported upstream from here.
- Not done: truncation, typesetters, glyph and path drawing
  (`CTFontDrawGlyphs`, `CTFontCreatePathForGlyph`), vertical text, tab
  stops, font collections, descriptor matching, the font manager
  beyond listing the families,
  `NSLayoutManager`/`NSTextStorage`/`NSTextView` (A6), text drawing
  modes other than fill.
- Tests: `tests/frameworks` `text` (with chained fixups) and
  `text-nopango`: attributed strings, fonts by Apple and host names and
  their fallback, metrics, lines (widths that add up, Arabic and Hebrew
  in visual order, joining, a combining mark over its base, kern,
  underlines, strikethrough, colours, global alpha, ink inside the
  measured bounds), frames (wrapping at words and characters, line 3's
  run offsets, alignment, right alignment ignoring trailing spaces,
  right-to-left natural alignment, indents, line heights, spacing, the
  fit, the text position kept), ASCII pictures of drawn text, and 300
  random strings (lone surrogates, controls, marks, mixed scripts) set
  as lines and in frames of odd sizes with the invariants checked.
  `tests/appkit` is the new suite §4 describes: `text.m` built for
  macOS 10.13, 11 and 14 at -O2, 11 at -O0, and with chained fixups,
  all under ARC (fonts, descriptors, paragraph styles and their
  immutability, string drawing into flipped and unflipped contexts,
  measuring, no current context). `test_frameworks` counts; `tests/sdk`
  compiles every new header, as Objective-C for AppKit's, and checks
  that each stub symbol is declared. Both text programs joined
  VALIDATION.md's stability runs.
- Full `make test`: test_frameworks 502, cli 94, objc 246, foundation
  447, appkit 11, frameworks 31, sdk 263; none failed. VALIDATION.md's
  stability runs (52 programs × 25 runs) and robustness runs (23,520
  Mach-O mutants; property lists, JSON, PNG and JPEG) passed.
- Mutants: 48 in the A3 modules (line 15 + 1, frame 12, textkit 10,
  font 4, bitmap 3, paragraph 2, cfattr 1). 47 caught, 5 of them only
  after the tests were extended (a mark's vertical offset, runs and
  indices of a frame's later lines, right alignment with trailing
  spaces) and one (the no-break space) added with its fix.
  1 equivalent: removing the clamp of `CTLineGetStringIndexForPosition`
  to the line's range (Pango returns indices within the line).
- Not as §4 describes: the leak check (FOUNDATION.md F1e) was not run on
  the text programs; valgrind is not in the build system.
- Counts: CoreFoundation 442, CoreGraphics 242, CoreText 93, AppKit 36,
  1513 symbols in all.
- Docs: FRAMEWORKS.md §1, §3, §6b (new), §7, §7a (new), §8–10; SDK.md;
  VALIDATION.md §5; the matrix (AppKit, CoreGraphics, CoreText rows);
  ARCHITECTURE.md; COMPATIBILITY_REPORT.md.

**A4, application core, offscreen (2026-12-26; commit 026e720 and the
A4 tests commit after it).**
- Drawing classes (FRAMEWORKS.md §7b): `NSColor` (component, pattern-free
  colours; the system colours from QuasarOS's palette in light and dark,
  DESKTOP.md DD-6, not Apple's values), `NSColorSpace`, `NSAppearance`,
  `NSBezierPath` and the `NSRect...` functions, `NSImage`,
  `NSImageRep` and `NSBitmapImageRep` (PNG and JPEG through A2's
  ImageIO), a complete `NSGraphicsContext`, and Foundation's
  `NSAffineTransform` and geometry functions.
- Application core (FRAMEWORKS.md §7c; `cocoa/view.nc`, `window.nc`,
  `event.nc`, `application.nc`): `NSResponder`, `NSView`, `NSWindow`
  with a bitmap backing (offscreen, AD-10), `NSScreen`, `NSCursor`,
  `NSEvent` with local monitors, `NSTrackingArea` and cursor rectangles,
  `NSApplication` (its event queue a common-mode run loop source;
  `nextEventMatchingMask:` raises off the main thread; `run`, `stop:`,
  `terminate:` with `applicationShouldTerminate:`, the last window
  closing, the action responder chain) and `NSApplicationMain`. Window
  and application delegates are zeroing weak references.
- The offscreen script (`QUASAR_APPKIT_SCRIPT`: clicks, drags, keys,
  typing, resizes, snapshots into `QUASAR_SNAPSHOT_DIR`) and `snapcmp`,
  which compares a snapshot with an expected PNG.
- Quasar's choices: bounds rotation keeps the bounds rectangle as set;
  views always clip to their bounds; `close` never releases the window
  (the window list's reference is dropped), whatever
  `releasedWhenClosed` says, so ARC programs stay right; one screen of
  1440x900 points (`QUASAR_SCREEN`), scale 1; the title bar is 28
  points and not drawn; shifted symbols on a US layout give the
  unshifted key's code. None was compared with macOS.
- Not done: `NSMenu` and controls (A6), the window system (A5),
  `NSPasteboard` (A5), global event monitors (return nil), layers
  (`wantsLayer` is kept and ignored), `NSImage`'s other formats and
  drawing with hints.
- Tests: `tests/appkit` `drawing`, `views` and `events` (the last with a
  script and a snapshot compared by `snapcmp`), each built for macOS
  10.13, 11 and 14 at -O2, 11 at -O0 and with chained fixups, under
  ARC; the script's and `snapcmp`'s negative cases (unknown commands,
  missing files, other sizes). Full `make test`: test_frameworks 511,
  cli 94, appkit 54, sdk 279; none failed. VALIDATION.md's stability
  runs (55 programs × 25 runs, now with `drawing-11`, `views-11` and
  `events-11` under its script) and robustness runs passed.
- Mutants: 27 in the A4 modules (application 9, view 6, event 5,
  window 2, nscolor 2, the geometry functions 2, the affine transform 1).
  27 caught, 5 of them only after the tests were extended: hit testing
  in a flipped superview, a window refusing the first mouse, the
  maximum size clamping a resize, the top left kept on a resize, and
  `applicationShouldTerminateAfterLastWindowClosed:` answered NO.
- Not as §4 describes: the leak check (FOUNDATION.md F1e) was not run;
  valgrind is not in the build system.
- Counts: Foundation 273, AppKit 103, 1606 symbols in all.
- Docs: FRAMEWORKS.md §7, §7b and §7c (new); SDK.md; VALIDATION.md §5;
  the matrix; ARCHITECTURE.md; COMPATIBILITY_REPORT.md.

**A5, the window system (2026-12-26; the A5 commit).**
- GTK 4 (4.8 or later) is opened with `dlopen` when `NSApplication`
  starts (`cocoa/gtkwin.nc`, 77 functions; `QUASAR_GTK_LIBRARY` names
  another file), AD-3 and AD-4. The offscreen backend (A4) is kept for
  `QUASAR_APPKIT_SCRIPT` and `QUASAR_APPKIT_BACKEND=offscreen`. Without
  GTK or without a display the program stops with status 5 and a
  message naming the offscreen backend. The application ID is the
  bundle identifier, else the program's name.
- AD-5: the main run loop polls GLib's main context with its own
  descriptors (`libraries/cf/runloop.nc`'s host poll), in every mode;
  GTK's callbacks only queue, and a run loop source does the work.
- Windows (AD-7): a `GtkWindow` with a drawing area painting the
  window's backing store, repainted when AppKit draws; title, sizes and
  limits, hiding, `miniaturize:` (minimized, and still counted as open
  for `applicationShouldTerminateAfterLastWindowClosed:`),
  `toggleFullScreen:` (new, with its four notifications and delegate
  methods), the close button through `performClose:`, the compositor's
  resizes keeping the top left. `NSScreen` from the first monitor.
- Input: pointer, drags, leaving, buttons, click counts, wheel and
  precise scrolling; keys with macOS virtual key codes by position,
  characters from GTK's input method (dead keys, compose) or the key's
  symbol, AppKit's function-key characters, repeats, flags-changed
  events; AD-9's mapping (Ctrl as Command by default,
  `QUASAR_COMMAND_KEY=super`); cursors by CSS name.
- `NSPasteboard` (`cocoa/pasteboard.nc`, 12 symbols): pasteboards by
  name, types, strings, data, URLs; the general pasteboard is the
  desktop's clipboard (strings as `text/plain;charset=utf-8`,
  `text/plain` and `UTF8_STRING`; PNG, TIFF, RTF, HTML, `text/uri-list`).
- The appearance from the session's link (DESKTOP.md DD-6) when
  `QUASAR_APPEARANCE` is unset.
- Quasar's choices: AO-1 is not decided; Quasar implements the
  recommendation (AD-9 (c)). Reading another program's clipboard waits
  at most two seconds. A window's frame origin is AppKit's own: Wayland
  does not tell clients where windows are. A minimized window stays
  open for the last-window check (macOS behaves so; not compared).
- Not done: scale factors above 1 (`backingScaleFactor` is 1), more than
  one screen, window levels and ordering on the desktop,
  `NSPasteboardItem`, property lists and promised data on pasteboards,
  drag and drop (A8), `NSMenu` (A6).
- Tests: `tests/window` (new, `make window-test`): programs under a
  headless labwc (wlroots' headless backend with pixman; GTK's cairo
  renderer, `GSK_RENDERER=cairo`, since its GL renderers draw nothing
  there), driven with `wtype` and `wlrctl`, checked with `grim` screen
  dumps searched for the offscreen backend's snapshots (`find.py`),
  `wl-paste` and `wl-copy`; no display, no GTK and an unknown backend
  as negative cases. The test tools are the package's test
  Build-Depends; without them the desktop checks are skipped. `tests/appkit`
  gains `pasteboard.m` (five builds, offscreen). `test_frameworks` checks
  the key-code table, key characters, modifier flags and the
  pasteboard's MIME types, which `wtype` cannot reach (its virtual
  keyboard has its own key codes).
- Not as §4 describes: text is pasted by `wl-paste` and copied by
  `wl-copy` (wl-clipboard, a Wayland client) rather than by a GTK
  program; key codes are checked by unit tests, not through the
  compositor; the screen dump is compared by containment of the exact
  snapshot pixels, not by `snapcmp`; labwc draws server-side
  decorations, so the title bar is the compositor's, not Quasar's. The
  leak check was not run (no valgrind).
- Full `make test`: test_frameworks 536, cli 94, appkit 64, window 88,
  sdk 280; none failed. VALIDATION.md's stability runs (56
  programs × 25 runs, now with `pasteboard-11`) and robustness runs
  passed.
- Mutants: 28 in the A5 code (gtkwin 20, pasteboard 3, window 3, view 1,
  the run loop's host poll 1). 27 caught, 7 of them only after the tests
  were extended: the top edge kept on the compositor's resize, a compose
  sequence, minimized rather than hidden (the compositor's state), the
  MIME types offered, the frame restored when leaving full screen, a
  redraw without a resize, and the suite's waits bounded (a program that
  never ended made the suite wait for its timeout). 1 equivalent here:
  giving Command keys to the input method changes nothing with GTK's
  simple input method, which passes them on (it would with IBus or
  Fcitx, AO-5).
- Counts: AppKit 119 (+12 for the pasteboard, +4 full-screen
  notification names), 1622 symbols in all.
- Docs: FRAMEWORKS.md §7, §7d (new), §10; SDK.md; VALIDATION.md §5;
  the matrix; ARCHITECTURE.md; COMPATIBILITY_REPORT.md; `debian/control`
  (labwc, wtype, wlrctl, grim, wl-clipboard as test Build-Depends).

**A6, controls and menus (2026-12-27).**
- `cocoa/control.nc` (A6a): `NSCell`, `NSActionCell`, `NSButtonCell`,
  `NSControl`, `NSButton`, `NSBox`, `NSImageView`,
  `NSProgressIndicator`; target and action through `NSApp`; the button
  types and their states; key equivalents on buttons; the key view loop
  (`cocoa/view.nc`, `cocoa/window.nc`: Tab and Shift-Tab) and focus
  rings. `cocoa/fields.nc` (A6b): `NSTextField`, `NSSecureTextField` and
  their cells with the field's own field editor and the delegate's
  editing messages and notifications; `NSSlider`, `NSStepper`,
  `NSSegmentedControl`. `cocoa/menu.nc` (A6c): `NSMenu`, `NSMenuItem`,
  validation, key equivalents through the key window and then the main
  menu, menus drawn over the window and tracked by `NSApp`'s
  `nextEventMatchingMask:` in the tracking mode, AD-8 (a)'s menu bar,
  context menus, `NSPopUpButton`. FRAMEWORKS.md §7e describes them.
- The window's area: with a main menu, a titled window's frame is its
  content, the title bar and the 24-point menu bar; the backing store,
  the GTK drawing area and the script's coordinates cover the content
  and the bar (`view.area_size`), and the menu module draws the bar and
  open menus after the views (`view.set_menu_hooks`). Windows ordered
  out when the main menu is set are fitted when ordered in.
- Quasar's choices: the QuasarOS look rather than Aqua (AD-6/DD-6); the
  field editor is the text field's own (no `NSText` until A7); menus are
  drawn inside their window (Wayland places no popups for a client);
  the release of the click that opened a menu does not choose; plain
  keys (function keys, Escape) reach the main menu only after the
  responder chain passed them on; key-equivalent labels follow AD-9.
- Not done: see FRAMEWORKS.md §7e (menus in windows of their own,
  scrolling menus, alternate items, `NSMatrix`, `NSColorWell`, small
  control sizes, cell drawing methods, undo in fields).
- Tests: `tests/appkit` gains `controls.m`, `fields.m` and `menus.m`,
  each driven by its AD-10 script in five builds, with snapshots in the
  light and dark appearances compared exactly (no text in them); the
  menus program also checks the menu model, validation, key equivalents
  and pop-up buttons directly, with `NSInternalInconsistencyException`
  and `NSRangeException` as negative cases. `test_frameworks` checks the
  pure parts (slider and stepper values, tick marks, segment widths,
  word boundaries with surrogates, progress fractions, image
  placement, key-equivalent labels).
- Full `make test` (on the A6 tree alone): test_frameworks 565, cli 94,
  objc 246, foundation 447, appkit 124, window 88, run 60, application
  37, framework 31, sdk 296, install 25; none failed. VALIDATION.md's
  stability runs (59 programs, now with the controls, fields and menus
  programs) and robustness runs (23520 mutated inputs) passed.
- Mutants: 32 in the A6 code (menu 16, control 6, fields 6, event 2,
  window 2). 27 caught at first; the other 5 were each answered by a
  test and then caught: a pasted line feed kept in a field (the fields
  script pastes a line feed and a return), the secure field copying its
  selection (the script selects the secure field's text before Copy and
  Cut; added after the full run, the fields program checked again with it
  gives the same output and snapshots), Option-Tab moving along the key view loop (the controls and
  fields scripts press it), Down acting as Up in an open menu (the menus
  script goes down three items, then up one), and the menu bar given to
  a window without a title bar (menus.m orders in a borderless window
  and checks its frame). 32 of 32 caught.
- Counts: AppKit 159 (+40: 16 in control, 18 in fields, 6 in menu),
  1662 symbols in all.
- Docs: FRAMEWORKS.md §7, §7e (new); SDK.md; the matrix;
  COMPATIBILITY_REPORT.md; ARCHITECTURE.md.

**A7, containers, layout and text views (2026-12-27).**
- `cocoa/scroll.nc` and `cocoa/table.nc` (A7a/b): `NSClipView`,
  `NSScroller`, `NSScrollView`, NSView's scrolling methods and the frame
  and bounds notifications; view-based `NSTableView` (only the visible
  rows have views), `NSTableColumn`, `NSTableHeaderView`,
  `NSTableRowView`, `NSTableCellView`, sorting by a clicked column,
  selection by clicks and keys, `NSOutlineView`. FRAMEWORKS.md §7f.
- `cocoa/lsolve.nc`, `cocoa/layout.nc`, `cocoa/container.nc`,
  `cocoa/controller.nc` (A7c): Quasar's own simplex solver with
  priorities solved lexicographically, `NSLayoutConstraint` and the
  anchors, intrinsic sizes, `NSStackView`, `NSSplitView`, `NSTabView`,
  `NSTabViewItem`, `NSViewController`, `NSWindowController`. §7g.
- `cocoa/textstore.nc` and `cocoa/textview.nc` (A7d): `NSTextStorage`,
  `NSTextContainer`, `NSLayoutManager` over CoreText's frame setter (one
  glyph per UTF-16 unit, one container per layout manager), `NSText` and
  `NSTextView` with the standard key bindings through NSResponder's new
  `interpretKeyEvents:`, mouse selection by characters, words and
  paragraphs, the pasteboard, undo through the responder chain's
  `undoManager` (NSWindow's own or its delegate's) with typing coalesced,
  the editing and selection notifications, sizing to the text and
  `+scrollableTextView`. §7h.
- Fixed on the way: Pango takes a foreground alpha of 0 as unset, so a
  transparent text colour drew opaque text (A3's `graphics/pango.nc` now
  gives such text the smallest alpha); the view change and tree hooks
  have eight slots (four modules now use each). The AD-10 script gains
  `tripleclick`.
- Quasar's choices: `allowsUndo` NO by default; Command-A, C, X, V and Z
  handled by a text view when no menu item took them; a text view in a
  clip view at least as tall as the clip view; the field editor stays the
  text field's own.
- Not done: see FRAMEWORKS.md §7f–§7h (the visual format language,
  layout guides, right-to-left, `NSSplitViewController`,
  `NSTabViewController`, several text containers, rich pasteboard types,
  find, spelling, marked text, TextKit 2).
- Tests: `tests/appkit` gains `scroll.m`, `tables.m`, `layout.m`,
  `containers.m` and `textview.m`, each driven by its AD-10 script in
  five builds with light and dark snapshots compared exactly (the text
  view's text is drawn in the clear colour); the negative cases raise
  `NSRangeException`, `NSInvalidArgumentException`,
  `NSInternalInconsistencyException` and `NSGenericException` as
  documented. `test_frameworks` checks the exports and the solver.
- Full `make test` on the final A7 tree: test_frameworks 584, cli 94,
  objc 246, foundation 447, appkit 224, window 88, run 60, application
  37, framework 31, sdk 319, install 25, and the other unit suites; none
  failed (the last `containers.m` case was added after it and its program
  rerun against the same build).
  VALIDATION.md's stability runs (64 programs, now with the five A7
  programs) and robustness runs (23520 mutated inputs) passed.
- Mutants: 34 in the A7 code (textview 16, textstore 7, container 3,
  scroll 2, table 2, controller 2, lsolve 1, layout 1), each run against
  `test_frameworks` and the A7 programs. 21 caught at first. Of the 13
  that survived, 11 were each answered by a test and then caught: a
  Command-click not becoming the anchor of a later Shift-click (the
  tables script Command-clicks a row, then Shift-clicks the next), a
  centred column stack between unequal insets, a collapsed split pane
  not shown again when dragged back out (the containers script drags it
  back), the appearance messages sent twice or not again after closing
  (containers.m shows the window again while visible, and after closing
  with a controller that adds a child's view in its `viewWillAppear`: the
  child appears once), the wrap width counting one padding, the insertion point at
  the end of a text ending with a newline, the goal column lost on a
  second Down, the end of a wrapped line, a word back from after a
  space, and the typing attributes taken from the character after the
  insertion point (textview.m checks each). One is equivalent (the
  pending edited range's end moved by `>` instead of `>=`: at equality
  both give the same end). One showed a rule to be redundant and wrong:
  forcing a text view in a clip view to the clip view's width (the
  scrollable text view follows it by its autoresizing mask, as on macOS;
  a text view without the mask keeps its width): the rule was removed
  and textview.m checks both. 32 of 32 non-equivalent mutants caught or
  answered.
- Counts: AppKit 225 (+66: 50 in A7a–c, 8 in textstore, 8 in textview),
  1728 symbols in all.
- Docs: FRAMEWORKS.md §7f, §7g, §7h (new); SDK.md; the matrix;
  COMPATIBILITY_REPORT.md; ARCHITECTURE.md.

**A8, panels, sheets and documents (2026-12-27).**
- `cocoa/modal.nc` and `cocoa/alert.nc` (A8a): `NSPanel`, modal loops
  and sessions (`runModalForWindow:`, `stopModal`,
  `stopModalWithCode:`, `abortModal`, `beginModalSession:`,
  `runModalSession:`, `endModalSession:`), the filter that drops input
  for windows behind a modal window or a sheet (with a beep; panels that
  `worksWhenModal` excepted; key downs pass to a window with a sheet, so
  its key equivalents work), sheets (`beginSheet:completionHandler:`,
  one at a time with the others queued, `endSheet:returnCode:`, the
  delegate messages and notifications) and `NSAlert` (laid out and drawn
  by Quasar, Return, Escape and Command-D, the suppression check box,
  `runModal`, as a sheet, `alertWithError:`). On the desktop a sheet's
  and a modal window's `GtkWindow` is modal and transient for its parent.
- `cocoa/filepanel.nc`, `cocoa/workspace.nc` and frame autosave in
  `cocoa/window.nc` (A8b): `NSSavePanel` and `NSOpenPanel` over GTK's
  `GtkFileDialog` (GTK 4.10 or later, looked up when first used) or, with
  the offscreen backend, the AD-10 script's new `choose PATH...` and
  `cancel`, checked as the dialog would; `NSWorkspace`'s `openURL:`,
  `openFile:` and `URLForApplicationToOpenURL:` over GIO and the
  desktop's MIME associations; `setFrameAutosaveName:` and the frame
  strings, kept in the user defaults, and `NSWindowController`'s
  `windowFrameAutosaveName`.
- `cocoa/document.nc` (A8c): `NSDocumentController` (types from the main
  bundle's `CFBundleDocumentTypes`, an untitled document at launch for a
  document-based application, new and open) and `NSDocument` (reading
  and writing, the change count fed by the undo manager, save, save as,
  save to, revert, closing an edited document with the "save changes"
  sheet); window controllers keep their window's title and edited state;
  the responder chain reaches the window controller, its document and the
  shared document controller.
- `cocoa/drag.nc` (A8d): dragging sessions between the views of an
  application (any window offscreen, the drag's own window on the
  desktop), `NSDraggingItem`, `NSDraggingSession`, the source and
  destination protocols and NSView's registration;
  `NSPasteboard writeObjects:` keeps every object it wrote.
- Added on the way: `blocks.native_block` (the frameworks' own completion
  handlers), window close hooks for documents, the drag hook ahead of the
  modal filter in `sendEvent:`.
- Quasar's choices: the defaults key `NSWindow Frame NAME`; one file
  panel waits at a time; a document shows its file name with the
  extension; Viewer types are not the default type.
- Not done: see FRAMEWORKS.md §7i (critical alerts and sheets of sheets,
  `allowedContentTypes`, the panels' delegates and accessory views,
  NSWorkspace's other services, autosaving and versions, the recent
  documents list, reviewing unsaved documents at termination, drags
  between applications and between an application's windows on the
  desktop: GTK's drag and drop is planned, the dragging image).
- Tests: `tests/appkit` gains `modal.m` (snapshots in both appearances),
  `panels.m` (frame autosave, NSWorkspace with a test handler installed
  in a private `XDG_DATA_HOME` and `mimeapps.list`, panels answered by
  the script) and its negative runs, `documents.m` built into Notes.app
  with document types and run with a private `HOME` (create, edit, undo,
  save through the panel, close answered Cancel, Don't Save and Save,
  reopen and find the content, revert, save as, save to, errors shown,
  the API checked directly; and a run without document types), and
  `dragdrop.m` (accepted, refused, failing, method-less, cancelled,
  covered and outside drops, a Move between windows); `pasteboard.m`
  checks several objects of a type. `tests/window` answers a sheet and a
  modal alert with keys, and GTK's file dialogs by typing a path and a
  name, under headless labwc. A drag on the desktop is not tested there
  (`wlrctl` cannot hold a button down); the session code is the same, the
  search for a destination is limited to the drag's window.
- Full `make test` on the A8 tree: test_frameworks 589, cli 94, objc 246,
  foundation 447, appkit 279, window 101, run 60, application 37,
  framework 31, sdk 327, install 25, and the other unit suites; none
  failed. VALIDATION.md's stability runs (67 programs, now with modal,
  panels and dragdrop) and robustness runs (23520 mutated inputs)
  passed.
- Mutants: 29 in the A8 code (document 7, drag 6, filepanel 5, modal 4,
  window 3, alert 2, pasteboard 2), each run against `test_frameworks`
  and the A8 programs. 22 caught at first. Each of the 7 that survived was
  answered by a test and then caught: a key equivalent for a window under
  its sheet (modal.m sends one: it passes), the panel's directory after
  a choice in another directory (panels.m saves into `sub`), a Viewer
  type listed first taken as the default type (documents.plist lists it
  first), the order of operations when a destination allows several
  (dragdrop.m's "copy" answers Copy or Move: Copy), a drop on a
  destination's unregistered subview, a destination without
  `prepareForDragOperation:` (YES by default), and a window in front of
  a destination (dragdrop.m's window C). 29 of 29 caught.
- Counts: AppKit 245 (+20: NSPanel, NSAlert, NSSavePanel, NSOpenPanel,
  NSWorkspace, NSDocument, NSDocumentController, NSDraggingItem,
  NSDraggingSession and their metaclasses, the sheet notifications),
  1748 symbols in all.
- Docs: FRAMEWORKS.md §7i (new); SDK.md; the matrix;
  COMPATIBILITY_REPORT.md; ARCHITECTURE.md.

**A10, validation (2026-12-27).**
- SDK samples (A10a): `samples/c/poster.c` lays out text with
  `CTLine` and `CTFramesetter` into a bitmap context, writes a PNG with
  ImageIO, reads it back with `CGImageSource` and compares the pixels,
  and refuses a cut-off PNG; a `CFRunLoopTimer` writes a pipe that a
  `CFFileDescriptor` reads. `samples/objc/checklist.m` is an AppKit
  application built in code: a menu with key equivalents, a text field,
  a view-based table of check boxes, an `NSAlert` sheet, `NSSavePanel`,
  its items in `NSUserDefaults` and its frame autosaved. `tests/sdk`
  builds both at -O0 and -O2 and runs the checklist by script with a
  private `HOME` twice, the second run finding what the first kept;
  poster is skipped, with a message, where Pango is missing.
- The report (A10b): COMPATIBILITY_REPORT.md §2c lists every class of §2
  as working, partial (with what is missing) or missing, each with its
  test; the matrix is updated. `tests/appkit` checks that a bundle whose
  Info.plist names `NSMainNibFile` is refused with status 5 and the
  message, not started without its interface (A9; since A9d, the main
  nib is loaded and only a nib that is missing or refused stops it).
- The image test (A10c): graphical applications needed a change in the
  desktop first, DESKTOP.md DD-12. `quasar list --tsv` gains a seventh
  field, graphical when the executable loads AppKit or Cocoa (read from
  its load commands, with bounds checks); entries for those say
  `Terminal=false`, and the launcher, Files and Settings start them
  without foot. AppKit's Wayland app ID follows DD-11 (`quasar.` and
  the bundle identifier), so the dock matches the window to its entry.
  `Checklist.app`, built from the sample with the packaged SDK, is then
  listed, started from the launcher, typed into and clicked through the
  compositor by the host (three items, two check boxes, Remove Done and
  its sheet answered with Return), quit with Ctrl+Q and found again with
  its items by an offscreen run; the dumps `checklist-dark` and
  `checklist-light` show it in both themes, and the host checks their
  colours. Image test: boot 1 174 and boot 2 178 guest checks, 53 host
  checks, none failed; the image built twice the same.
- An SDK gap found by the sample: `fcntl.h` declared `fcntl` without
  its commands; `F_GETFL` and `F_SETFL` (Darwin's values, translated by
  the runtime and tested by `tests/run`'s files.c) are now declared and
  checked at compile time by `tests/sdk`'s layout.c. Lightweight
  generics (`NSArray<NSString *> *`) are not in the headers; the report
  lists them as missing.
- Package build on the A10 tree: test_frameworks 589, cli 94, macho 51,
  objc 246, ObjC runtime 66, foundation 447, appkit 280, window 101,
  run 60, application 37, framework 31, sdk 339, install 25,
  integration 27, the desktop's unit and command suites and the package
  tests (128) and repository tests (29); none failed. The first build
  stopped on a segmentation fault in `tests/foundation`'s repeated
  `threads.m` runs that about 10,600 further runs did not reproduce;
  COMPATIBILITY_REPORT.md §5 keeps it as an open defect with what was
  tried.
- VALIDATION.md's runs: stability 69 programs (now with poster and the
  checklist, the checklist with a fresh `HOME` each time), none failed;
  robustness 24000 mutated inputs, and the plist, JSON and image
  checkers' mutants, none failed.
- Counts: AppKit 245, unchanged (A10 added no AppKit interface).
- Docs: SDK.md, COMPATIBILITY_REPORT.md (§2c, §3, §5, §6), the matrix,
  VALIDATION.md, APPLICATIONS.md, FRAMEWORKS.md §7d, DESKTOP.md DD-4 and
  DD-12, IMAGE.md.
- What this does not show: Quasar runs AppKit programs written for its
  SDK, built from source with it. It still runs no general macOS
  application: applications built by Xcode load nibs or storyboards (A9,
  AO-3), and use frameworks and classes §2 leaves out.

**A9a, the material and the notes (2026-12-28).**
- Material, listed with where each file came from, its SHA-256, its
  licence and its source revision in `tests/appkit/nibs/SOURCES.md`: 52
  nibs from five open-source projects, each paired with the `.xib` it was
  compiled from. Keyed archives: VLC 3.0.24 (27, GPL-2.0-or-later),
  Sparkle 1.16.0 (4, MIT) and Breakpad 0.1.3 (1, BSD-3-Clause), all
  from VLC's macOS build. NIBArchive: Cyberduck 9.7.0 (18, GPL-3.0) and
  Sparkle 2.9.4 (2, MIT), from Cyberduck's build. Both builds are
  downloaded from the projects' own servers (VLC's checksum matches
  VideoLAN's published one); GitHub's release downloads are not
  reachable from the development container.
- Committed: the seven MIT and BSD nibs, with their `.xib` files and
  licence texts (304 KB), and entries in `debian/copyright`. Not
  committed: the 45 GPL nibs. GPL allows redistribution with the
  corresponding source, but whether the repository, which has no licence
  of its own yet, carries GPL test files is the owner's decision.
  `tests/appkit/nibs/fetch.sh DIR` fetches them and checks the archives
  and each extracted nib against recorded SHA-256 sums; tried with a
  truncated archive in its cache (downloaded again), a wrong nib sum and
  a wrong archive sum (both refused, nothing left behind).
- docs/NIBS.md: where nibs are (files, and per-version files in a nib
  directory with Quasar's rule for choosing), the two containers, the
  NIBArchive tables and value types, the object graph both containers
  share (`NSIBObjectData`, placeholders, class swappers, window
  templates, connectors, resources), and how nibs differ from their
  `.xib` (alignment-rectangle frames, compiler-made menu items). Each
  statement was checked against the files with `tools/nibprobe.py`, a
  Python study aid that is not built, installed or used by a test;
  Quasar's reader is NovaC (A9b). Two guesses failed and were dropped:
  objects' values in object order, and unsigned integers.
- Checked: all 20 NIBArchive files parse exactly under the notes'
  reading; changed header numbers and a truncated file are refused; the
  buttons, text fields and menu items of all 52 nibs match their sources,
  every difference explained.
- Next, A9b: read both containers in NovaC into one object graph (the
  keyed archive through F4d's reader), with the notes' checks, damaged
  files refused, and the material in `tests/appkit` (the fetched part
  when `fetch.sh` has run, with a message when it has not).

**A9b, both containers into one graph (2026-12-28).**
- `support/nib.nc` (NovaC) reads a NIBArchive file or a keyed archive,
  chosen by the first bytes, into one graph in the keyed archive's model
  (NIBS.md §7): objects with a class and fields; strings and numbers as
  values; collections with `NS.objects` and `NS.keys` lists; a root.
  NIBArchive is read with every check of NIBS.md (header, table order
  and sizes, varints, UTF-8 keys and class names, value types, every
  reference inside the objects, every value owned by exactly one object,
  nothing after the classes), then strings, numbers and collections are
  checked and folded. Keyed archives are read with `support/plist.nc`
  (the binary property-list reader that F4d's `NSKeyedUnarchiver` also
  uses) and checked against the archive's rules. Every refusal says
  where and why. `choose` is NIBS.md's rule for a nib directory.
  `write_nibarchive` writes a graph back as NIBArchive (strings become
  `NSString` objects, integers take the smallest width, 32-bit floats
  stay 32-bit). Nothing in AppKit uses the graph yet; decoding is A9c.
- Settled from the material: a NIBArchive dictionary's elements
  alternate key, value (57 keys, all strings, Cyberduck's attribute
  dictionaries).
- Tests: `test_nib` (167: a byte-level NIBArchive writer for a
  12-object sample, each refusal of the reader with its reason, the
  folding, a keyed sample with 10 kinds of damage, `choose`, UTF-8);
  `make nib-test` (`tests/appkit/nibs/run.sh`, 79 with the fetched
  material, 33 without): the seven committed nibs read, survive the
  round trip, and give the summaries recorded in
  `tests/appkit/nibs/expected` (their classes and window titles); the
  same window in both containers gives the same dump; cut, renumbered,
  re-archived and zeroed copies are refused with their reasons;
  `NIB_MATERIAL=DIR` adds the 45 GPL nibs from `fetch.sh`, skipped with
  a message otherwise. `tests/validate/nibcheck.nc` does the checks (a
  graph's references and lists inside it; written as NIBArchive and
  read back, the same dump, and the same file when written again).
- Checked against independent readings: on all 52 nibs, each class's
  count equals the probe's (NIBArchive) or Python `plistlib`'s (keyed
  archives), with `NSString` and `NSNumber` left out and the keyed root
  counted; the 49 windows' titles equal their `.xib` files' (nine
  windows have no `title` there and an empty one in the nib). Reading
  all 45 fetched nibs, with the round trip, takes 134 ms.
- Mutants of `support/nib.nc`: 22, all caught after two tests were
  added (a reference to the object count; a 32-bit float marked).
- VALIDATION.md: `nibcheck` joins the robustness checkers, its two
  fixtures and the seven committed nibs mutated: robustness 270 mutants
  read, none failed; memcheck 99 runs (the nine fixtures and ten mutants
  of each), no errors.
- Next, A9c: decode §2's classes from the graph (windows from their
  templates, views, controls, cells, menus, tables, constraints, the
  placeholders and custom objects), unknown classes and keys logged.

**A9c1, the coder (2026-12-28).**
- AD-13 decided (one coder over A9b's graph; the key check). Before
  writing it, the 52 nibs were surveyed: 98 classes, 1328 pairs of a
  class and a key. 51 of the classes are Quasar's; with the nib's own
  entries and the cells and helper entries that their owners will read
  (AD-13), 24 of the 52 nibs use nothing else. The other 28 use classes
  §2 leaves out: `NSUserDefaultsController` (14 nibs, with bindings),
  `NSPanGestureRecognizer` (12), `NSSearchField` (5), `NSMatrix` (4),
  `NSArrayController` (4), WebKit's `WebView` (2), `NSComboBox`,
  `NSTokenField`, `NSToolbar` (1 each). As AD-11 requires, those nibs
  will fail with the class named; whether §2 grows is for after A9.
- `cocoa/nibcoder.nc`: `_QuasarNibDecoder` (NSCoder; the keyed decoding
  messages from the graph; each object made once, cycles through objects
  kept, a collection containing itself refused; values, collections,
  `NSMutableString`, `NSNull`), the nib's own entries (NIBS.md §8: the
  root, `NSIBObjectData` as a record, File's Owner, the Application
  placeholder, custom objects, class swappers, the six kinds of
  connector as records), the key check with the keys read and not
  applied, and `nibcoder.decode` (bytes and an owner in; the record, or
  the failure, out). Every failure is logged once and nothing is
  returned. `NSCoder` gains the geometry methods (FOUNDATION.md F4d,
  `NSKeyedArchiver.h`).
- Tests: `test_nibcoder` (49: nibs written byte by byte, now with
  `tests/support/nibwrite.nc` shared with `test_nib`, decoded through
  test classes; every value type and decoding message; the root as the
  given owner; the Application placeholder as the shared application,
  which exists before the nib as in a program; a child referring to
  itself; each object made once; outlet and action records; a class
  swapper; a custom object; a nil owner; 20 refusals with their
  messages: classes not there, keys not read, wrong types, nil from
  `-initWithCoder:`, collections holding themselves or nil, a reference
  to the root, connections that are not connectors, files that are not
  nibs or are cut short). `archive.m` (Foundation suite, five builds):
  the geometry methods through `NSKeyedArchiver` and back; the first
  version of them released strings they did not own, which the suite
  caught as a crash.
- Mutants: 16 of `nibcoder.nc`, all caught after the test made the
  shared application before decoding (the mutant that made the
  Application placeholder with `-init` was otherwise equivalent).
- Checked on the studied nibs with a scratch program (not committed):
  all 52 are refused, as they must be until A9c2–A9c4, each with the
  class named: 39 at `NSWindowTemplate` (A9c3), 4 at `NSView`, 3 at
  `NSMenu`, 3 at `NSCustomView`, 2 at `NSTableCellView`, and VLC's
  `MainMenu` at a custom object of class `NSFontManager`. That is a
  further class §2 leaves out, which the survey missed because a custom
  object names its class as a string.

**A9c2a, views, colours, fonts and images (2026-12-28).**
- A9c2 split in two: (A9c2a) views, custom views, colours, fonts, image
  resources; (A9c2b) cells and controls, whose flag words are still to
  learn from the `.xib` files.
- `cocoa/nibviews.nc`: `-initWithCoder:` for `NSView`, `NSColor` and
  `NSFont`, and the coder's entries `NSCustomView` and
  `NSCustomResource` (NIBS.md §9, with the `NSvFlags` bits and the
  evidence for each). `nibcoder.nc` gains hooks for entries that are
  not classes, and the failure calls a class's `-initWithCoder:` uses to
  refuse a value it cannot read (`coder_fail`). The SDK declares
  `-initWithCoder:` on the three classes, for subclasses calling super;
  encoding is not implemented and not declared.
- Tests: `test_nibcoder` 80 (31 new): a view with its frame, flags
  (hidden, the mask, autoresizesSubviews, the focus ring type), two
  subviews (one from `NSFrameSize`, one a custom view of a test class,
  sent `-initWithFrame:` with its frame), next key view,
  translatesAutoresizingMaskIntoConstraints, priorities, wantsLayer and
  clipsToBounds; colours (a system catalog colour, a catalog colour
  Quasar lacks taking its fallback, RGB with and without alpha, white);
  fonts (by name and size; a missing font as the system font at its
  size); an image resource the application lacks as nil; refusals:
  flag bits not read, a subview that is not a view, a custom view class
  missing or not a view, a view key nothing reads, a colour space not
  read, `NSRGB` that is not numbers, a catalog colour without fallback, a
  resource that is not an image.
- Mutants: 10 of `nibviews.nc`; 9 caught at first, and the survivor
  (the hugging priority's two axes swapped) showed the test used the
  default 250, so it now uses 300 and 700; 10 of 10.
- Unit, SDK (339) and Foundation (447) suites pass.
- The studied nibs, with the scratch program: still all refused, now
  further on: 39 at `NSWindowTemplate` and 3 at `NSMenu` (A9c3), 4 at
  `NSLayoutConstraint` (A9c4), 4 at a control's key `NSEnabled` and 1 at
  `NSTextFieldAlignmentRectInsetsVersion` (A9c2b), VLC's `MainMenu` at
  `NSFontManager`. No view was refused for its flags.

**A9c2b, cells and controls (2026-12-28).**
- Learned from the material first (NIBS.md §10): the four flag words
  bit by bit against 673 cells paired with their `.xib` elements, and
  the finding that the control's copies of its cell's settings are not
  reliable (48 disabled cells under controls marked enabled; the
  control's alignment uses the building machine's `NSTextAlignment`
  values), so the cell's flags are applied.
- `cocoa/nibcontrols.nc`: `-initWithCoder:` for `NSCell` (and its Quasar
  subclasses), the keys of `NSControl`, `NSButton`, `NSTextField`,
  `NSSlider`, `NSStepper`, `NSSegmentedControl`, `NSImageView`, `NSBox`,
  `NSProgressIndicator`; `NSNumberFormatter`, `NSParagraphStyle`,
  `NSImage` and `NSBitmapImageRep` (with a TIFF reader for the
  uncompressed images the material has); entries for
  `NSDecimalNumberPlaceholder`, `NSAttributedString`, `NSLocale`.
  `nibviews.nc` gains a registry: a decoded view is set up by its Quasar
  class's own setup function (not by sending `-initWithFrame:`, which a
  program may override) and each class reads its own keys.
  `nibcoder.nc` gains entries read by their owner (the cells of the
  controls that keep their state themselves, segments, image sources,
  rounding handlers). The SDK declares `-initWithCoder:` on `NSCell`,
  `NSImage`, `NSBitmapImageRep`, `NSParagraphStyle` and
  `NSNumberFormatter`.
- Not applied, as Quasar has no setting for them (planned where they
  matter): line break modes, cells' formatters, alternate images,
  transparent buttons, tick mark positions, box border types.
- Tests: `test_nibcoder` 123 (43 new): a button and its cell (title,
  alternate title, key equivalent, state, disabled, size, alignment,
  image position, bordered, tag, action, continuous, font), a program's
  button subclass (its `-initWithFrame:` not run), a text field, a number
  formatter, a decimal number, an attributed string, a locale, a
  paragraph style, a slider, a stepper, a segmented control with its
  segments, an image view, a box (its content view once), a progress
  indicator, an image from TIFF (its pixels); 15 refusals: flag bits not
  read in three words, an image position, a button type, bezel styles
  that disagree, an owned cell referenced twice or shared by two
  controls, a program subclass of a cell Quasar does not have, a cell of
  the wrong class, a formatter attribute, compressed TIFF, an image
  source name, tab stops, keys nothing reads.
- The first run found two faults the design had: `install()` runs under
  the class lock, which `objc_getClass` takes (a deadlock: classes are
  now looked up with the lock held), and `-setButtonType:` reset the
  alignment the flags had set (the type is now applied first). The test
  found a third: centre and right were swapped, from the assumption that
  the cell used other values than Quasar's SDK.
- Mutants: 13 of `nibcontrols.nc`, `nibviews.nc` and `nibcoder.nc`; 12
  caught at first; the survivor (an owned entry taken twice) needed a
  test of two controls sharing a cell; one mutant was equivalent (the box
  removing its content view before adding it again, which
  `-addSubview:` does) and the line was removed. 13 of 13.
- Unit, SDK (339) and Foundation (447) suites pass.
- The studied nibs: still all refused; the ones not stopped at a window
  now get past their controls and stop at pop-up buttons and menus
  (A9c3), constraints (A9c4) or `NSSearchField` (outside §2).

**A9c3, windows, menus, pop-up buttons, tab views (2026-12-28).**
- Learned from the material first (NIBS.md §11): the window flags from 36
  templates paired with their `.xib` windows; the menu items' targets
  that are Quasar's own business (all 57 submenu items, 165 pop-up
  items); the absent `NSKeyEquivModMask` meaning no modifiers.
- `cocoa/nibwindows.nc`: `NSWindowTemplate` entries become windows of
  their class; `-initWithCoder:` for `NSMenu`, `NSMenuItem` and
  `NSTabViewItem`; the keys of `NSPopUpButton` (with its
  `NSPopUpButtonCell` read as an entry the button reads) and `NSTabView`.
  `menu.nc` keeps a menu's nib name (`_NSMainMenu`, ...) for A9d.
  `nibcoder.nc`: the nib's records drop the entries their owner reads
  (the records list every object, cells included), room for 16 hooks.
  `nibcontrols.nc`: `NSButtonImageSource` decoded as a shared value (one
  entry serves all of a nib's check boxes, which A9c2b's owned entry
  refused). The SDK declares `-initWithCoder:` on `NSMenu`, `NSMenuItem`
  and `NSTabViewItem`.
- A fault found on the way: the records' flag stayed set while
  collections inside the records were decoded, so a cell inside such a
  collection was skipped; A9c2b's test of a cell referenced twice failed
  and showed it. The flag now covers the records' own elements only.
- Tests: `test_nibcoder` 158 (35 new): a panel with its content view,
  title, style, size, flags and two check boxes sharing an image source;
  a main menu with its nib name, an item's key equivalent, modifiers,
  action, tag and state, a separator, a submenu, a disabled item; a
  pop-up with its menu and selection; a tab view with two items, the
  selected one's view shown once; the records without the pop-up's cell;
  15 refusals: a window class not available or not a window's, style,
  backing and flag bits, a subtitle, a toolbar, a key nothing reads,
  modifier bits, a mnemonic, a pop-up selection that disagrees, a
  program's pop-up cell, a tab view type, a selected tab not the tab
  view's, a string where a button image belongs.
- Mutants: 18 of `nibwindows.nc`, `nibcoder.nc`, `nibcontrols.nc`; 17
  caught at first; the survivor (a string taken for an image source)
  needed the last refusal above. 18 of 18; A9c2b's 13 still caught.
- Unit, SDK (339), Foundation (447), AppKit (280) and nib (33) suites
  pass.
- The studied nibs: 4 of 52 now decode whole (Cyberduck's main menu,
  VLC's playlist menu and accessory view, Sparkle's status window).
  The others stop at Auto Layout constraints (21, A9c4), table, text
  and image view keys (6, A9c4), a program's class (14: VLC's and
  Cyberduck's own windows, views and cells, which only the program can
  provide, A9d), and classes outside §2 (7: `NSSearchField`, `NSMatrix`,
  `NSToolbar`, `NSArrayController`, `NSUserDefaultsController`,
  `WebView`, `NSFontManager`).

**A9c4a, scroll views, tables, outlines, text views (2026-12-28).**
- Learned from the material first (NIBS.md §12): the flag words of 27
  scroll views, their clip views and scrollers, 8 tables and outlines
  and 5 text views with their text system, paired with their `.xib`
  elements by frame; the cursor type in link attributes (13, the
  pointing hand) and VLC's `$null` string where a table's data source
  is none.
- `cocoa/nibtables.nc`: the keys of `NSScrollView` (its parts from their
  own keys; its pan gesture recognizer an entry it reads), `NSClipView`,
  `NSScroller`, `NSTableView`, `NSOutlineView`, `NSTableHeaderView` and
  `NSTextView` (its shared data, text container, layout manager and text
  storage entries it reads); `-initWithCoder:` for `NSTableColumn` (its
  header cell read by the column, its data cell decoded and not applied)
  and `NSCursor` (type 13 alone). `nibviews.nc`: a view class can take
  its subviews from its own keys (the scroll view), and `NSvFlags` stored
  negative no longer stops the decoder (a range check in the conversion,
  found by the survey on the first hidden scroll view).
  `nibcontrols.nc`: the image view's `IBNSShadowedSymbolConfiguration`
  read and not applied. The SDK declares `-initWithCoder:` on
  `NSTableColumn` and `NSCursor`.
- Tests: `test_nibcoder` 192 (34 new): a hidden scroll view with its
  border, scrollers, scroll amounts and clip view holding a table of two
  columns (identifier, title, widths, resizing, an image data cell), the
  table's flags, row height, grid, spacing, header view and `$null` data
  source; a table without a header view; a scroll view with a text view,
  its text, attributes, flags and sizes; the records without the header
  cell and the gesture recognizer; 16 refusals: scroll view, clip view,
  scroller, table, text view and shared data flag bits, scroll amounts
  that differ, a magnification, a gesture recognizer's action, a data
  source, a program's header cell, a paragraph style, a fixed-width text
  container, a cursor type, a table's cell nibs (`NSNib`, A9d); the
  image view's symbol configuration skipped.
- Mutants: 29 of `nibtables.nc` and `nibviews.nc`; 28 caught at first;
  the survivor (a header view kept when the archive has none) needed the
  table without one above. 29 of 29; A9c3's 18 and A9c2b's 13 still
  caught.
- Unit, SDK (339), Foundation (447), AppKit (280) and nib (33) suites
  pass.
- The studied nibs: still 4 of 52 decode whole. No nib stops at a scroll
  view, table, text or image view any more; the others stop at Auto
  Layout constraints (25, A9c4b), a program's class (15: VLC's and
  Cyberduck's own windows, views, tables, text fields and cells, A9d),
  and classes outside §2 (8: `NSSearchField`, `NSMatrix`, `NSToolbar`,
  `NSArrayController`, `NSUserDefaultsController` twice, `WebView`,
  `NSFontManager`). Whether the tables and text views behind those
  decode whole is seen once constraints decode (A9c4b).

**A9c4b, constraints, split views, stack views (2026-12-28).**
- Learned from the material first (NIBS.md §13): the keys of 3,200
  constraints, 3 split views and 27 stack views. The standard space
  (`NSSymbolicConstant` `NSSpace`, 195 constraints) is stored in no nib
  and documented by Apple without a value; the 201 symbolic constraints
  of the paired `.xib` files show 20 at a superview's edge and 8 between
  siblings in 189, which Quasar uses (the 12 others, and the
  alternatives, in NIBS.md §13).
- `cocoa/nibstack.nc`: `NSLayoutConstraint` `-initWithCoder:` (the
  constraint A7c makes; attributes A7c does not provide fail, so the 44
  `lastBaseline` constraints of 6 VLC nibs are refused by name); the keys
  of `NSSplitView` and `NSStackView` (its `NSStackViewContainer` an entry
  it reads, giving the arranged views). `nibviews.nc`: a view's
  constraints are installed after its class's keys, each checked to lie
  in the view's subtree (Quasar's `addConstraint:` raises otherwise).
  `nibcoder.nc`: a hook can make its entry's object known before reading
  the rest (`hook_object`), which a custom view does: 6 nibs whose root
  custom view has constraints to itself were refused as a cycle. The SDK
  declares `-initWithCoder:` on `NSLayoutConstraint`.
- Tests: `test_nibcoder` 220 (28 new): a custom view with four
  constraints (the standard space to the edge and between siblings, a
  width at priority 750 with an identifier, a multiplier and relation,
  the defaults when absent); a split view (vertical, thin, all subviews
  arranged; thick when the style is absent); a stack view with two
  arranged views, its orientation, alignment, distribution, spacing,
  insets, hugging and a constraint of its own; the records without the
  container; 15 refusals: a baseline attribute, archived copies that
  disagree, another symbolic constant, a relation, a priority, an item
  that is not a view, a constraint outside its view's subtree, a divider
  style, some subviews arranged, a clipping resistance, a hierarchy that
  is not flat, custom spacing, a distribution, another stack view's
  container, a trailing gravity area.
- Mutants: 27 of `nibstack.nc` and `nibviews.nc`; 24 caught at first;
  the survivors (the default multiplier and divider style, the
  constraints' order) needed the three checks above. 27 of 27;
  A9c4a's 29, A9c3's 18 and A9c2b's 13 still caught.
- Unit, SDK (339), Foundation (447), AppKit (280) and nib (33) suites
  pass.
- The studied nibs: 19 of 52 now decode whole (4 before A9c4). The
  others stop at a program's class (18: VLC's and Cyberduck's own
  windows, views, tables, text fields and cells, A9d), classes outside
  §2 (13: `NSArrayController` and `NSUserDefaultsController` 3 each,
  `WebView` 2, `NSToolbar`, `NSTokenField`, `NSSearchField`, `NSMatrix`,
  `NSFontManager`) and baseline constraints (2).

**A9c5, every nib compared with its `.xib` (2026-12-28).**
- `tests/validate/nibobjects.nc` (built as `nibobjects`, used by the
  nib suite): decodes a nib with Quasar's AppKit and prints its objects
  in a canonical form; `tools/xibobjects.py` (a study aid in Python, as
  `nibprobe.py` is) prints a `.xib` in the same form; NIBS.md §14 gives
  the form and the four things it leaves out because the nib compiler
  changes them (sibling order, window positions, Auto Layout frames,
  document views' frames).
- The nib suite: each of the 52 nibs decodes or is refused with the
  reason recorded in `expected/decoding.txt` and
  `decoding-material.txt` (19 decode, 33 refused by name); the committed
  `SUStatus` has its `.xib`'s objects; the damaged copies are refused by
  the decoder with status 1. `compare.sh` compares the fetched material
  with its sources: 18 of the 19 decoded nibs give their `.xib`'s text,
  Cyberduck's `Edit` differs only in its archived root frame.
- Faults the comparison found, fixed: a split view divided its subviews
  again when its direction was decoded (now set without adjusting,
  `container.nib_set`), and runs shared the home where windows save
  their frames, so a decoded window took an earlier run's frame (each
  run now has its own home).
- Tests: `test_nibcoder` 221 (a split view's subviews keep their
  archived frames); nib suite 43 without the material, 90 with it.
  Mutants: the two of the split view's change caught; A9c4's 56, A9c3's
  18 and A9c2b's 13 as before.
- Unit, SDK (339), Foundation (447), AppKit (280) and nib suites pass.

**A9d, nib loading (2026-12-28).**
- `cocoa/nibload.nc`: `NSNib` (`initWithNibNamed:bundle:`,
  `initWithNibData:bundle:`, `instantiateWithOwner:topLevelObjects:`,
  and `initWithCoder:` for a table's archived cell nibs), `-[NSBundle
  loadNibNamed:owner:topLevelObjects:]`, `-[NSObject awakeFromNib]`
  (nothing). Loading follows Apple's nib object life cycle: decode,
  connect (outlets through the setter or the instance variable, actions,
  user-defined runtime attributes), `awakeFromNib`, show the windows
  visible at launch; NIBS.md §15 gives each connector and Quasar's
  choices. Bindings and help connectors are refused before anything is
  connected (planned with the controllers the binding nibs use).
- `NSApplicationMain` loads `NSMainNibFile` with the application as
  File's Owner (its `_NSMainMenu` the main menu); a missing or refused
  main nib stops the program with status 5 and the reason; a
  storyboard (`NSMainStoryboardFile`) too. `NSViewController loadView`,
  `NSWindowController loadWindow` and `NSDocument makeWindowControllers`
  load their nibs instead of raising or warning.
- `NSTableView registerNib:forIdentifier:`, `registeredNibsByIdentifier`,
  cell views made from a registered nib; a table's archived cell nibs
  are registered.
- Nibs found in the bundle's resources and `.lproj` directories; a nib
  directory gives `keyedobjects.nib` or the `keyedobjects-N.nib` for
  Quasar's macOS version.
- SDK: `AppKit/NSNib.h`, `AppKit/NSNibLoading.h`, `registerNib:` in
  `NSTableView.h`.
- Tests: `test_nibcoder` 260 (loading with every connector kind, the
  three refusals, the visible window and main menu, bundles with `.lproj`
  and nib directories, a view controller's nib, a table's registered and
  archived cell nibs); `tests/appkit` 289 (`NibApp.app` started from its
  main nib for macOS 11 at -O2 and -O0, a main nib with a missing class
  and a missing main nib refused with status 5); the nib suite 44, 92
  with the material (each nib loaded for no owner: 17 of the 19 that
  decode load, 2 are refused for bindings). The support module
  `tests/support/nibframe.nc` (the test nibs' frame) is shared by the
  unit test and `tests/validate/mainnib.nc`. Mutants: 27 of the loader,
  the table's registration and the view controller, all caught.
- Found on the way: the Foundation suite's archive fuzz made a binary
  property list whose UID is beyond a signed 64-bit integer, and the
  conversion to `{CF$UID = n}` stopped the program; such a UID is now
  refused with the reason (`libraries/cf/plist.nc`, a test in
  `test_frameworks`, its mutant caught).
- Unit (`test_nibcoder` 260, `test_frameworks` 590), SDK (341),
  Foundation (447), AppKit (289) and nib (44; 92 with the material)
  suites pass.

**A9e, the A9 record (2026-12-28).** A9 is done. What its plan asked
for, and what was done:
- *Each studied nib loaded and compared with its `.xib`.* All 52 are
  decoded or refused with one reason (NIBS.md §14: 19 decode, 33
  refused at a program's class, a class outside §2 or a baseline
  constraint); the 19 are compared with their `.xib` sources (18 the
  same, one explained difference); each is loaded (17 load, 2 refused
  for bindings). The outcomes are committed
  (`tests/appkit/nibs/expected/`) and checked by the nib suite.
- *The applications started from their own nibs.* None of the studied
  applications can run under Quasar: their nibs name the programs' own
  classes, and the programs need libraries Quasar does not have (VLC
  libvlc and its modules, Cyberduck a Java runtime, Sparkle and Breakpad
  are frameworks inside other applications). In their place
  `tests/appkit`'s NibApp.app is started from its own main nib
  (Quasar's test material) and checked by its output; it is not
  snapshotted, as its window has text, which the suite's exact
  snapshot comparison avoids.
- *Nibs built into `tests/appkit` programs from Quasar's own material.*
  `tests/validate/mainnib.nc` writes NibApp's main nib; the unit tests'
  nibs (`tests/support/nibframe.nc`, `nibwrite.nc`) cover every class
  NIBS.md lists, every connector and every refusal.
- *Damaged nibs refused, in VALIDATION.md's robustness runs.* The nib
  mutants are read (`nibcheck`), decoded and loaded (`nibobjects`):
  each is loaded or refused with a reason, none crashes or hangs (270
  mutants at the default size, 57 of them past the container reader).
- *The status-5 refusal replaced by loading, kept for a missing nib.*
  `NSApplicationMain` loads `NSMainNibFile`; a missing or refused main
  nib, and a storyboard, stop with status 5 and the reason.
- Mutants over A9: 13 (A9c2b), 18 (A9c3), 29 and 27 (A9c4), 2 (A9c5),
  27 (A9d), all caught. Not done, planned: bindings
  (`NSNibBindingConnector`, with `NSUserDefaultsController` and
  `NSArrayController`), help anchors, storyboards, baseline constraints
  (A7c), and the classes outside §2 the studied nibs use (`NSToolbar`,
  `NSSearchField`, `NSTokenField`, `NSMatrix`, `WebView`, `NSFontManager`
  as an object), each refused by name.
- Docs: NIBS.md §1–§15, this record, COMPATIBILITY_REPORT.md §2c and
  the matrix, FRAMEWORKS.md (`NSApplicationMain`, tables, controllers,
  documents), VALIDATION.md §5.
- Suites: unit, SDK (341), Foundation (447), AppKit (289), nib (44; 92
  with the material) and the validation suite's robustness section
  (24000 Mach-O mutant runs, the format checkers and the nib mutants)
  pass.

**A11a, the binding core (2026-12-28).** Plan: AD-14 and the A11 row in
§4 (A11a the core and the controls' bindings; A11b
`NSUserDefaultsController`; A11c `NSObjectController`,
`NSArrayController` and the tables' bindings; A11d the survey and the
record).
- `cocoa/bindings.nc`: `NSKeyValueBindingCreation` on `NSObject` over
  F6b's key-value observing (a `_QuasarBinding` observer per binding,
  in an association of the bound object), what each binding sets
  (FRAMEWORKS.md §7j), the options, the markers and
  `NSIsControllerMarker`, the exported names (27 symbols). The controls
  tell it when the user changed them: `control.nc` before a control
  sends its action, `fields.nc` and `textview.nc` when text changes and
  when editing ends.
- Foundation: `objc/ftransform.nc` (`NSValueTransformer`, the named
  transformers, 6 symbols); `validateValue:forKey:error:` and
  `validateValue:forKeyPath:error:` in `objc/fkvc.nc`.
- Nibs: `nibload.nc` makes `NSNibBindingConnector`s (NIBS.md §16) and
  refuses, by name, a binding, option or transformer Quasar does not
  have and a binding with no owner; `nibobjects --load` loads for a
  stand-in owner so bindings to File's Owner can be made. Sparkle's
  `SUStatus` and VLC's `TimeSelectionPanel` now load (19 of the 19
  studied nibs that decode).
- Found on the way: AppKit did not export `NSNib`'s class symbols,
  though `NSNib.h` declared the class (A9d; `nibapp.m` never named the
  class). Exported now (`nibload.nc`), with a check in
  `test_frameworks`.
- SDK: `AppKit/NSKeyValueBinding.h`, `Foundation/NSValueTransformer.h`,
  the validation methods in `NSKeyValueCoding.h`.
- Tests: `tests/appkit/programs/bindings.m` with `bindings.script` in
  the five builds (Sparkle's `SUStatus.nib` loaded for an owner and its
  bound controls checked as the owner changes; the transformers;
  validation; every binding and option from a model to the view; the
  markers; unbinding; a freed bound view; the exceptions; then typing,
  Return, Tab, a stepper, a checkbox and a slider setting the model,
  one value refused by validation); `test_nibcoder` (bindings from a
  nib made after their previous connector, with their options, kept in
  step with the owner; the four refusals); `test_frameworks` (the
  symbols). Suites: unit (`test_nibcoder` 270, `test_frameworks` 593),
  SDK (341), Foundation (447), AppKit (299), nib (44; 92 with the
  material) pass.
- Mutants (run after the commit, with A11b): 35 over `ftransform`,
  `fkvc`, `bindings`, `fields`, `textview`, `control` and `nibload`,
  each checked by `bindings.m`; 30 caught at first (one of them a link
  failure: without `NSNib`'s symbols no program naming the class links).
  Survivors, each with its fix: a reverse transformation skipped and a
  value set back through a transformer that is not reversible (now
  `bindings.m`'s negated checkbox and `NSIsNil` checkbox); a mutant that
  did not build (rewritten, caught); binding a name again without
  unbinding first, which is equivalent (the replaced record's dealloc
  removes its observation; `bindings.m` now binds a field twice all the
  same). 9 over the nib connectors, checked by `test_nibcoder`: 7 caught;
  a binding made twice (now caught: the owner is read 3 times while the
  nib loads); and NSNull as a connector's end, which is equivalent (a
  nib loaded for no owner gives nil there; NSNull stands for no owner
  only in the nib's own records).
- Not done, planned: the controllers (A11b, A11c), the bindings of
  pop-up buttons, segmented controls, search fields and tables,
  `textColor`, `font`, `optionDescriptionsForBinding:`,
  `NSUnarchiveFromData`, `NSSecureUnarchiveFromData`.

**A11b, `NSUserDefaultsController` (2026-12-28).**
- `cocoa/bindctl.nc` (new, 4 symbols): `NSController` (the editors
  registered with `objectDidBeginEditing:`, `isEditing`,
  `commitEditing`, `discardEditing`) and `NSUserDefaultsController`
  with its `values` proxy (FRAMEWORKS.md §7j). Quasar's readings of the
  documentation: the initial values are the controller's fallbacks, not
  written to the defaults; `revertToInitialValues:` removes their keys
  from the defaults; the proxy tells its observers of a key only when
  the key's value changed, and not while the key has an unapplied
  change.
- Foundation: `NSUserDefaultsDidChangeNotification` (`objc/fdefaults.nc`;
  posted for values and domains set or removed, not for
  `registerDefaults:`), which the proxy observes.
- Nibs: the controller Interface Builder places is the shared one
  (`NSSharedInstance`, NIBS.md §16); one that is not is refused by name.
  Sparkle's `SUAutomaticUpdateAlert`, Cyberduck's `Preferences` and
  VLC's `MainMenu` now load (22 of the 52 studied nibs).
- Found on the way, fixed: `NSWindow`'s frame autosave (A8b) released
  the defaults key it made, which `stringByAppendingString:` had
  already autoreleased; the pool then released it again. No test
  drained a pool after giving a window from a nib an autosave name;
  loading `SUAutomaticUpdateAlert.nib` crashed at the end of the
  program. Found with gdb on the host, the object's autorelease traced
  to `setFrameUsingName:force:`.
- SDK: `AppKit/NSController.h`, `AppKit/NSUserDefaultsController.h`;
  the notification in `NSUserDefaults.h`.
- Tests: `bindings.m` (the shared controller; a checkbox bound to
  `values.<key>` both ways; a text field through a controller that
  does not apply immediately: initial values, unapplied changes,
  `revert:`, `save:`, `revertToInitialValues:`, nil through `values`;
  changes made outside heard, others not; the editors; Sparkle's
  `SUAutomaticUpdateAlert.nib` loaded and its checkbox kept in step with
  the user defaults), run with a fresh `HOME`; `defaults.m notify` in the
  Foundation suite (what posts the notification, and what does not);
  `test_nibcoder` (the shared controller decoded; one not shared, and
  one without `NSSharedInstance`, refused); `test_frameworks` (Foundation
  280, AppKit 278 symbols). Suites: unit (`test_nibcoder` 274,
  `test_frameworks` 595), SDK (345), Foundation (449), AppKit (299), nib
  (92 with the material) pass.
- Mutants: 15 over `bindctl`, `fdefaults` and the window's fix; 13
  caught at first; a pending change overwritten by a change made
  outside (now caught: `bindings.m` counts what an observer hears while
  a change is pending); the notification of a persistent domain (caught
  by `defaults.m notify`, the other runner). Equivalent and removed
  instead: `+automaticallyNotifiesObserversForKey:` on the controller
  for `hasUnappliedChanges` (the key has no setter for key-value
  observing to replace).
- Not done, planned: the controls do not register as editors
  (`NSEditorRegistration`) yet; `NSObjectController` and
  `NSArrayController` (A11c).

**A11c, `NSObjectController`, `NSArrayController`, the tables' bindings (2026-12-28).**
- `cocoa/arrayctl.nc` (new, 4 symbols): `NSObjectController` and
  `NSArrayController` (subclasses of A11b's `NSController`), and the
  selection proxy (FRAMEWORKS.md §7j). Quasar's readings of the
  documentation: objects are added at once (Apple defers `add:` to the
  run loop); the content is arranged again after each change made
  through the controller, not when an object's value changes; objects
  are compared by identity; a preserved selection keeps the selected
  objects still arranged; an empty selection with `avoidsEmptySelection`
  becomes the first object. The proxy observes one key after
  `selection.` (a longer key path is answered, and observed to its first
  key).
- `cocoa/bindings.nc`: the `content`, `contentArray`, `contentObject`
  and `selectionIndexes` bindings (4 more symbols, the names); a
  column's `value` binding (`arrangedObjects.<key>`), observed to its
  first key; objects added or removed through a controller set back on
  the model; a table shows its rows again when its content or a column's
  binding is removed. `cocoa/table.nc`: a table with a `content` binding
  has a row per bound object; a bound column gives the cell view's
  `objectValue` and its text field's value; the table's selection is set
  back through `selectionIndexes`.
- Nibs (NIBS.md §16): the array controller's keys (flags written only
  when YES; `NSObjectClassName`; `NSDeclaredKeys` and Core Data's
  `_NSManagedProxy` read, not applied). An `NSUserDefaultsController`
  that is not the shared one (Sparkle's permission prompts have one,
  bound to nothing) is now a new controller, no longer refused. Sparkle
  1.16.0's `SUUpdatePermissionPrompt` and 2.9.4's macOS 11 variant load
  (24 of the 52 studied nibs); 2.9.4's 10.13 variant now stops at
  `NSTableViewStyle`, an `NSTableView` key A9 does not read; VLC's
  `LogMessageWindow` still stops at `NSToolbar`, a class Quasar does not have.
- Found on the way, fixed (A9d): an outlet set directly in an instance
  variable (no setter) was stored without a retain; an ARC class's
  strong variable then released it when its object was deallocated, one
  release too many. Sparkle 2.9.4's nib connects `_moreInfoView` so, and
  `controllers.m` aborted at the end (an object of a class the runtime
  no longer knew, traced with gdb on the host to the owner's
  `.cxx_destruct`). It is now set as `setValue:forKey:` sets an instance
  variable (retained, the old one released), which is how Apple
  documents outlets being connected on macOS. A variable declared
  `__weak` is set the same way (the runtime does not read ivar layouts,
  nor does KVC): planned.
- SDK: `AppKit/NSObjectController.h`, `AppKit/NSArrayController.h`; the
  four names in `NSKeyValueBinding.h`.
- Tests: `controllers.m` (new, in the AppKit suite, five builds): the
  object controller (content, the selection and its markers, a field
  bound to `selection.name`, `newObject`, `objectClass`, `add:`,
  `remove:`, not editable, `prepareContent`, `contentObject` set back);
  the array controller (the defaults, what observers hear, sorting,
  filtering, `arrangeObjects:`, preserving the selection or not, the
  common value and the markers, setting through the selection, a field
  with placeholders, the filter cleared on insertion, inserted objects
  selected or not, `insert:`, `remove:`, the arranged indexes,
  `selectNext:`, `selectPrevious:`, not editable, `contentArray` set
  back, `exposedBindings`); a table bound to an array controller
  (`content`, `selectionIndexes` both ways, the columns' values, sorting,
  adding, unbinding); Sparkle's two loadable `SUUpdatePermissionPrompt`
  nibs with an owner: the array controller from the nib, the table's
  rows from the owner's `systemProfileInformationArray`, and again when
  it changes. `test_nibcoder`: an array controller decoded (its flags,
  absent ones NO; `NSObjectClassName` its `objectClass`); refused: an
  unknown key, an array controller's key on an object controller,
  `NSDeclaredKeys` that are not strings, an `NSObjectClassName` that is
  not a string, a managed proxy with a key; the user defaults
  controller that is not shared (a new one; `NSAppliesImmediately` read,
  absent NO); the instance variable outlet holds a retain of its own.
  `test_frameworks` (AppKit 286 symbols). Suites: unit (`test_nibcoder`
  284, `test_frameworks` 596), SDK (347), Foundation (449), AppKit (309),
  nib (92 with the material) pass. (One Foundation run failed
  `task.m`'s `interrupt` line: the suite had been started with `&` from
  a non-interactive shell, which ignores SIGINT, and the child `sleep`
  inherited that. Started without `&`, it passes; nothing in A11c
  touches `NSTask`.)
- Mutants: 20 over `arrayctl`, the table bindings and the outlet fix,
  run against `controllers.m` with both Sparkle nibs; 15 caught at
  first. Of the 5 that survived: the class name ignored and the array
  flags read for an object controller were caught by `test_nibcoder`
  (the other runner); `canSelectNext` off by one at the last object,
  `insert:` while not editable, and `automaticallyPreparesContent` from a
  nib were untested, and are now caught (`controllers.m` selects the
  last object and tries `insert:`; `test_nibcoder` wakes an object
  controller that prepares its content).
- Not done, planned: `NSTreeController`, `NSDictionaryController`; the
  controls as editors (`NSEditorRegistration`); the
  `contentArrayForMultipleSelection`, `contentValues`, `selectedObject`
  and `sortDescriptors` bindings; arranging again when objects' values
  change (`automaticallyRearrangesObjects`); `NSFilterRestrictsInsertion`
  (kept, not applied); cell-based tables.

**A11d, A11 closed (2026-12-28).**
- The material surveyed again (NIBS.md §16): 17 of the 52 studied nibs
  have bindings (95 connectors) or a controller; 7 load (Sparkle's
  `SUStatus`, `SUAutomaticUpdateAlert`, two `SUUpdatePermissionPrompt`
  variants; Cyberduck's `Preferences`; VLC's `MainMenu`,
  `TimeSelectionPanel`); the other 10 stop before their bindings, at an
  application's own class, `WebView`, `NSToolbar`, `NSTableViewStyle` or
  a constraint attribute. Read from the decoded graph, every binding of
  those 10 nibs is one Quasar provides, with options and transformers it
  knows, except the `predicate` binding of VLC's search field. 24 of the
  52 studied nibs load in all (A9d: 17; A11a–A11c: 7 more).
- Mutants run again over the final code, because A11c changed
  `bindings.nc`, `bindctl.nc` and `nibload.nc`: A11a's 35 (34 caught; the
  one left is the equivalent A11a recorded) and 9 for nibs (8; the
  equivalent recorded), A11b's 15 (13 against `bindings.m`, the
  persistent domain's against `defaults.m notify`; the nib mutant no
  longer applied, A11c having rewritten that code, and was restated as
  3: every nib controller taken for the shared one,
  `NSAppliesImmediately` ignored, `NSDeclaredKeys` not checked; all
  caught by `test_nibcoder`). A11c's 20 are in its record.
- Suites on the final tree: unit (`test_nibcoder` 284, `test_frameworks`
  596), SDK (347), Foundation (449), AppKit (309), nib (92 with the
  material) pass.
- What A11 gives: Cocoa bindings in programs and nibs (AD-14) for the
  controls, tables, text views and windows; value transformers and
  key-value validation; `NSUserDefaultsController`, `NSObjectController`
  and `NSArrayController` (FRAMEWORKS.md §7j). This does not make any
  application run: the nibs that load are an application's interface
  without its program code (COMPATIBILITY_REPORT.md).
- Planned, not in A11: the controls as editors
  (`NSEditorRegistration`); `NSTreeController`,
  `NSDictionaryController`; the bindings of pop-up buttons, segmented
  controls and search fields (`predicate`), `textColor`, `font`; the
  controllers' `contentArrayForMultipleSelection`, `contentValues`,
  `selectedObject`, `sortDescriptors`; `optionDescriptionsForBinding:`;
  `NSUnarchiveFromData` and `NSSecureUnarchiveFromData`; weak instance
  variables set by key-value coding and outlets (ivar layouts).

**A12a, loading with stand-ins, the plan (2026-12-29).**
- AD-15 and A12 in §4: the next milestone chosen from what the studied
  nibs need of AppKit once their applications' own classes are stood
  in.
- `tests/validate/nibobjects.nc`: `--stand-ins FILE` loads FILE as
  `--load` does; when the loader refuses an application class with its
  base class (a class swapper's "(a subclass of Y)", a custom object, a
  custom view, a window template's `NSWindowClass`), an empty subclass of
  that base is registered with the runtime (it answers nil for keys it
  does not have and ignores values set for them) and the nib is loaded
  again. A name beginning with NS is never stood in, nor a class whose
  base Quasar does not have (VLC's `VLCSliderCell`: Quasar has no
  `NSSliderCell` class). NIBS.md §17.
- The nib suite: each nib loaded with stand-ins, against
  `expected/standins.txt` and `standins-material.txt`; damaged copies
  refused with nothing stood in. 28 of the 52 studied nibs load with
  stand-ins (24 without); what stops the other 24 is AD-15's list.
- Mutants: 3 over the stand-ins (a name beginning with NS stood in, a
  custom view stood in as an `NSObject`, no stand-in made), all caught
  by the nib suite; the first two only by the material's comparison (no
  committed nib has a custom view or an NS-named custom object).
- Suites: nib (97 with the material) passes; nothing else changed.

**A12b, baselines and the table style (2026-12-29).**
- `cocoa/layout.nc`: `NSLayoutAttributeLastBaseline` (11, also
  `NSLayoutAttributeBaseline`) and `NSLayoutAttributeFirstBaseline` (12)
  are y attributes in constraints and anchors (`firstBaselineAnchor`,
  `lastBaselineAnchor`). In the solver a baseline is the view's top plus a
  factor of its height plus a constant (`lsolve.add_constant`): 0 and 0
  for a view's first baseline and 1 and 0 for its last when it has no
  text (`NSView`'s documented offsets of 0); for text fields, buttons and
  pop-up buttons, which draw one line of their cell's font centred in
  their bounds, half the height and the line's ascent less half its
  height ("Xg" laid out in the cell's font, `textkit.line_block`). A class
  overriding `firstBaselineOffsetFromTop` or
  `lastBaselineOffsetFromBottom` is asked at the start of each layout.
  `NSView` answers both, and `baselineOffsetFromBottom`, from the same
  forms (FRAMEWORKS.md §7g).
- `NSStackView`: a row aligned by firstBaseline or lastBaseline puts each
  arranged view's baseline on the first view's (`cocoa/container.nc`).
- Nibs (`cocoa/nibstack.nc`): constraints with attributes 11 and 12
  decode; the standard space (`NSSymbolicConstant`) on a baseline fails by
  name, as Quasar's standard spaces are between edges (none of the 46
  baseline constraints of the studied nibs has one).
- `NSTableView`'s `style` (`NSTableViewStyle` 0 to 4, another value
  raises) and `effectiveStyle` (automatic is full width); kept, and rows
  are drawn as before in every style. The nib key `NSTableViewStyle` is
  read (0 to 4; another value fails).
- SDK: the attributes, anchors and offsets in `NSLayoutConstraint.h`;
  `NSTableViewStyle`, `style`, `effectiveStyle` in `NSTableView.h`.
- Tests: `layout.m` (in its five builds) solves baselines between text
  fields of 11 and 30 points, a button of 18 on a label's last baseline,
  a plain view and a class with its own offsets, the offset following a
  height constraint (+10 for 20 taller), a row stack view aligned by first
  baseline across three fonts, the refusals (a baseline with a width,
  with leading, with a constant, attribute 13) and the table's style.
  Frames are rounded to whole points, so baselines solved equal are
  checked to half a point. `test_nibcoder` (289): a baseline constraint
  decoded, the standard space on one refused, the margin attribute 13
  refused, the table style read, an out-of-range style refused.
  `controllers.m` loads Sparkle 2.9.4's 10.13 `SUUpdatePermissionPrompt`
  variant too.
- The studied nibs: Sparkle 2.9.4's 10.13 variant and Cyberduck's
  `Navigation` now load (26 of 52; 30 with stand-ins); VLC's `Open` stops at its own classes
  and, with stand-ins, at a text field cell whose `NSContents` is neither
  a string nor an image; `MediaInfo` with stand-ins stops at
  `VLCHUDSegmentedCell` (expected/*.txt).
- Mutants: 14 over the layout code against `layout.m` (13 caught; the
  one left, the first baseline taken from the last line, is equivalent
  for the one-line sample Quasar measures) and 3 over the nib code
  against `test_nibcoder` (all caught).
- Suites: unit (`test_nibcoder` 289, `test_frameworks` 596), SDK (347),
  Foundation (449), AppKit (309), nib (97 with the material) pass.
- Not done: `viewForFirstBaselineLayout`/`viewForLastBaselineLayout`;
  the baselines of multi-line text fields (taken as one line's); drawing
  by table style; the standard space between baselines.

**A12c, the search field (2026-12-29).**
- `cocoa/search.nc`: `NSSearchFieldCell` (a text field cell) and
  `NSSearchField` (a text field), written from AppKit's documentation of
  the two classes and `NSSearchFieldDelegate` (FRAMEWORKS.md §7e): the
  search and cancel buttons (`NSButtonCell`s aimed at the cell, 20 points
  each side of the text, the cancel button only while there is text, a
  click sending the action only when released over the button), the
  rects, sending the search on Return, the buttons, each change
  (`sendsSearchStringImmediately`), only Return and the buttons
  (`sendsWholeSearchString`) or 0.25 seconds after typing pauses (an
  incremental search; Quasar's figure), the delegate's
  `searchFieldDidStartSearching:`/`searchFieldDidEndSearching:`, recent
  searches (`maximumRecents`, `recentsAutosaveName` saved in the user
  defaults under Quasar's own key), copies. `cocoa/fields.nc` gained the
  cell's left and right text insets (text rect, hit testing, cell size)
  and a hook its subclass uses after each edit and on Return.
- `cocoa/bindings.nc`: the search field's `predicate` binding
  (`NSPredicateFormat` required and parsed when binding, `$value`
  replaced by the search string, nil for an empty string, the view
  setting the model only; `NSDisplayName` kept);
  `NSPredicateBinding`, `NSPredicateFormatBindingOption`,
  `NSDisplayNameBindingOption`.
- Nibs (`cocoa/nibcontrols.nc`): `NSSearchFieldCell`'s
  `NSSearchButtonCell`, `NSCancelButtonCell` (button cells aimed at the
  cell with the archived actions; another class, target or action fails),
  `NSMaximumRecents`, `NSSearchFieldFlags` (`06 00 00 00` in all five of
  the material; other bytes fail, their meaning being undocumented); the
  text completion keys are read and not applied (NIBS.md §10).
- SDK: `AppKit/NSSearchField.h` (with `NSSearchFieldDelegate`),
  `AppKit/NSSearchFieldCell.h`, the binding names in
  `NSKeyValueBinding.h`.
- Tests: `search.m` (in its five builds, with a fresh HOME) checks the
  cell, buttons, rects and cell size, recents (duplicates, the maximum,
  a non-string refused, autosaved and read back by another field),
  copies, replaced and reset buttons, the predicate binding's refusals
  with their reasons, then drives three fields by `search.script`: an
  incremental search sent after the pause and on Return, each change
  sent, the whole string sent only on Return, a click placing the caret
  after the search button's room, the cancel button (clearing; pressed
  and released elsewhere: nothing; not there while empty), the search
  button, the delegate's start and end, the filter predicate set and
  cleared, the recents left; snapshots in both appearances.
  `test_nibcoder` (298): a search field nib decoded (the buttons, the
  maximum, the cell editable and incremental), the three refusals (flags,
  a button's action, a button that is not a button cell), and a loaded
  search field whose `predicate` binding, with VLC `LogMessageWindow`'s
  format, sets File's Owner's property and clears it.
  `test_frameworks` (597) resolves the classes and binding names.
- The studied nibs: Cyberduck's `Profiles` now loads (27 of 52);
  `Transfer` and `Browser` load with stand-ins (33); VLC's `MainWindow`
  now stops at a subclass of `NSSliderCell` and `LogMessageWindow` (whose
  `predicate` binding Quasar now makes) at `NSToolbar`
  (expected/*-material.txt).
- Mutants: 20 over `search.nc`, `fields.nc` and `bindings.nc` against
  `search.m` and 5 over the nib code against `test_nibcoder`, all caught
  (the first run left three: a button released elsewhere, the text
  insets, the format check; `search.m` gained the checks that catch
  them).
- Suites: unit (`test_nibcoder` 298, `test_frameworks` 597), SDK (349),
  Foundation (449), AppKit (329), nib (97 with the material) pass.
- Not done (planned): the search menu (`searchMenuTemplate`) and the
  recents menu, `centersPlaceholder`, `NSSearchToolbarItem`, the
  `recentSearches` and `recentsAutosaveName` bindings.

**A12d, the matrix and the token field (2026-12-29).**
- `cocoa/matrix.nc`: `NSMatrix`, written from AppKit's documentation of
  the class (FRAMEWORKS.md §7e): a grid of cells (row by row) of one
  `cellSize` with `intercellSpacing`, flipped; cells made from
  `prototype` or `cellClass`; rows and columns added, inserted, removed,
  renewed; cells put in, found by point, cell and tag; `sizeToCells`,
  `autosizesCells`; the radio, highlight, list and track modes with
  their selection rules (`allowsEmptySelection`, `selectionByRect`,
  Shift and Command clicks, drags); `sendAction`, `sendDoubleAction`;
  the arrows and the space bar; the value methods from the selected
  cell; drawing (button cells as buttons with the key cell's focus ring,
  other cells their title, highlighted on the accent colour).
  `cocoa/control.nc` lends it the button drawing with an explicit focus.
  Quasar's choices: `initWithFrame:`'s cell size 100 × 17 and spacing
  1 × 1; `allowsEmptySelection` YES by default (Interface Builder's).
- `cocoa/tokens.nc`: `NSTokenFieldCell` (a text field cell) and
  `NSTokenField` (a text field), from AppKit's documentation of the two
  classes and `NSTokenFieldDelegate`: the value an array of represented
  objects drawn as tokens before the text being typed; typed text
  tokenized at `tokenizingCharacterSet` (the comma by default) and when
  the editing ends (Return, before the action; Tab; a click), each piece
  through the delegate's represented object and `shouldAddObjects:`;
  display strings and styles from the delegate or `tokenStyle`;
  `completionDelay` kept. Quasar's choices: `stringValue` joins the
  display strings with ", "; Delete with nothing before the caret removes
  the last token; `+defaultCompletionDelay` is 0. `cocoa/fields.nc`'s
  edit hook became a list (search and token fields each add theirs) with
  two more moments: Delete at the start, and the editing about to end.
- Nibs (`cocoa/nibcontrols.nc`, NIBS.md §10): `NSMatrix` (`NSMatrixFlags`
  as the seven studied radio matrices have them, 0x44000000 with the
  autosizing bit 0x00800000; other flags, a cell class Quasar lacks, a
  prototype that is no cell, a cell count other than rows × columns or
  an entry that is no cell fail; the cell that is on is selected when
  -1 is archived); `NSTokenField` (`NSTokenFieldVersion` 2,
  `NSDragTypes`; a cell that is not an `NSTokenFieldCell` fails) and
  `NSTokenFieldCell` (`NSTokenStyle` 0 to 4, `NSCompletionDelay`,
  `NS.representedObjects` an array; otherwise it fails).
- SDK: `AppKit/NSMatrix.h`, `AppKit/NSTokenField.h` (with
  `NSTokenFieldDelegate`), `AppKit/NSTokenFieldCell.h` (`NSTokenStyle`).
- Tests: `matrix.m` checks the grid (frames, spacing, hit testing, adding,
  inserting, removing and renewing rows and columns, the selection kept
  or cleared), the modes' selection, the actions and the refusals, then
  drives a radio matrix (clicks, a disabled row, a drag, a double click,
  the arrows), a list matrix (a Shift click selecting the rectangle, a
  Command click, a double click, a disabled cell) and a highlight matrix
  by `matrix.script`; `tokens.m` checks the value (arrays, strings, an
  object, nil), the tokenizing set, the delegate's objects, display
  strings and refusals, copies and the refusals, then types into three
  fields by `tokens.script` (a token at a comma, the rest on Return before
  the action, a refused and a filtered token, Delete, Tab ending the
  editing, a field without delegate, a paste holding two commas);
  snapshots of both in both
  appearances (the token field's tokens have empty display strings, in
  four styles). `test_nibcoder` (314): a radio matrix nib (its cells,
  the derived selection, `NSCellClass`, `NSProtoCell`) and its five
  refusals; a token field nib after Host's (style, delay, represented
  objects, drag types) and its four refusals. `test_frameworks` (599)
  resolves the three classes.
- The studied nibs: Cyberduck's `Host` now loads (28 of 52; 34 with
  stand-ins); `Bookmark`'s token field class swapper is refused for its
  text field cell; VLC's four nibs with matrices now stop later
  (`StreamOutput` at `NSComboBox`, `ConvertAndSave` at a binding that
  needs its owner, `SimplePreferences` at an `NSTextFieldCell`'s
  `NSContents`; expected/*-material.txt).
- Mutants: 22 over `matrix.nc` against `matrix.m` (one, the selection
  derived from a nib, against `test_nibcoder`), 7 over the matrix's nib
  code and 7 over the token field's against `test_nibcoder`, 18 over
  `tokens.nc` against `tokens.m` with its snapshots: all caught. The
  first runs left seven: a removed column's selection, a disabled cell
  in list mode, the selection by rectangle, the double action, a plain
  cell in highlight mode, the nib selection, and tokenizing at every
  comma of a paste; `matrix.m`, `matrix.script` and `tokens.script`
  gained the checks that catch them.
- Suites: unit (`test_nibcoder` 314, `test_frameworks` 599), SDK (352),
  Foundation, AppKit (369), nib (97 with the material) pass.
- Not done (planned): for `NSMatrix`, `tabKeyTraversesCells` (kept),
  editing text cells in place, `NSMatrixDelegate`, autoscrolling, tool
  tips by cell, `setSelectionFrom:to:anchor:highlight:`; for
  `NSTokenField`, completions, selecting and editing tokens, tokens'
  menus, the delegate's pasteboard methods, drops, wrapping tokens to
  more lines, `NSTokenFieldCellDelegate`.

**A12e, the material surveyed again; A12 closed (2026-12-29).**
- AD-15 chose the standard classes the studied nibs need, measured by
  loading with stand-ins. Over A12 the nibs that load as they are went
  from 24 to 28 of 52 (A12b–A12d: Cyberduck's `Profiles` and `Host`
  among them) and with stand-ins from 28 to 34; every class AD-15 named
  (baseline constraints, `NSTableViewStyle`, `NSSearchField`, `NSMatrix`,
  `NSTokenField`) is done, tested and decoded from the material.
- What stops the 18 nibs that still do not load with stand-ins, first
  stop each (expected/standins-material.txt): subclasses of
  `NSSegmentedCell` and `NSSliderCell` 6 (VLC's `AudioEffects`,
  `MediaInfo`, `VideoEffects`, `DetachedVideoWindow`, `MainWindow`,
  `VLCFullScreenPanel`: Quasar reads those cells into their control, so
  there is no cell class to subclass, A9c2); a text field cell whose
  `NSContents` is a number 2 (VLC's `Open`, 0; `SimplePreferences`, 5 and
  the decimal numbers 100 and 50, beside a formatter: Quasar's cells take
  a string or an image there); and once each `NSComboBox`
  (`StreamOutput`), `NSToolbar` (`LogMessageWindow`), `NSFontManager`
  (`VLCStatusBarIconMainMenu`), `WebView` 2 (VLC's `Help`, Sparkle
  1.16.0's `SUUpdateAlert`; WebKit), an `NSButtonFlags` bit Quasar does
  not read (Breakpad's `Breakpad`), a help anchor
  (Cyberduck's `Info`), a formatter refused as "of the 10.0 behaviour"
  (`SyncTracks`; its `.xib` says 10.4: AD-16 corrects this),
  a binding to File's Owner that needs the real owner (`ConvertAndSave`),
  and Cyberduck's `Bookmark`, whose class swapper makes a token field of
  a text field with a text field cell (refused by name, A12d). Loading as
  they are, 24 do not load; 19 of them stop first at the applications'
  own classes (`CDListView`, `VLCHUDTextFieldCell` and the others in
  expected/loading*.txt).
- Options after A12 (AD-16 replaces these, after checking them against
  the `.xib` sources): (1) number contents of text field cells and the
  10.0 formatter behaviour (small, in the material: 3 nibs); (2)
  `NSComboBox` and `NSToolbar` (one nib each, both §2-adjacent standard
  classes); (3) subclassable slider and segmented cells (6 nibs, but it
  changes how A9c2 decodes those controls); (4) `NSFontManager`, help
  anchors, WebKit (left out: outside §2, or a web engine). Recommended:
  (1) then (3), which reach the most nibs for the least new surface; not
  started (planned), as no milestone after A12 is set yet.
- Mutants were run for each part (A12b–A12d records), all caught; no
  code changed in A12e.
- Suites at the close: unit (`test_nibcoder` 314, `test_frameworks`
  599), SDK (352), Foundation (449), AppKit (369), nib (97 with the
  material) pass (ad040f8).
- Quasar still runs no general macOS application: the nibs load as
  interfaces for stand-in owners; the applications' code (VLC needs
  libvlc, Cyberduck Java) does not run here.

**A13a, the formatter behaviour (2026-12-29).**
- `cocoa/nibcontrols.nc`: an `NSNumberFormatter`'s `formatterBehavior`
  (in `NS.attributes`) is read before its settings. 1040, the 10.4
  behaviour Quasar's formatter has (F7b), is applied as before; 1000, the
  10.0 behaviour, fails by that name; another value or none fails too.
  The numbers come from the material (AD-16: the `.xib` sources' `10_0`
  archived as 1000, `custom10_4` and `default10_4` as 1040), since Apple's
  documentation names the cases without them. This corrects A9: until
  now 1000 was taken for the 10.4 behaviour, so a 10.0 formatter's
  attributes were applied as 10.4 settings and the 10.4 formatters were
  refused under the 10.0 name.
- Tests: `test_nibcoder` (317): the fields nib's formatter now archives
  1040 and is applied as before; formatters with 1000, with 7 and without
  `formatterBehavior` are refused with their reasons.
- The studied nibs (expected/*-material.txt): no count changes (28 of 52
  load, 34 with stand-ins). VLC's `SyncTracks` gets past its four 10.4
  formatters and stops at a subclass of `NSStepperCell`
  (`VLCHUDStepperCell`); Cyberduck's `Bookmark` (decoded, loaded and with
  stand-ins) and VLC's `ConvertAndSave` (with stand-ins) now stop at their
  10.0 formatters, which they reached before without being refused.
- Mutants: 4 over the new checks (1000 accepted, other values accepted,
  none accepted, the two values swapped) against `test_nibcoder`: all
  caught.
- Suites: unit (`test_nibcoder` 317) and nib (97 with the material) pass.
- Not done (planned, AD-16 option 3): the 10.0 behaviour (its format
  strings and the `NS.*` keys).

**A13b, cells' formatters (2026-12-30).**
- `cocoa/control.nc`: `NSCell`'s `formatter` (retained, after the cell's
  other state: `NSCell` grew by one slot, and the text field, search and
  token field cells now place their state after their superclass's size
  instead of at fixed offsets) and `NSControl`'s, which is its cell's.
  The value is shown through `stringForObjectValue:` (the field editor
  starts with `editingStringForObjectValue:` where the formatter has it);
  `setStringValue:` and setting a formatter convert a string with
  `getObjectValue:forString:errorDescription:`, keeping it when they
  cannot. Written from AppKit's documentation of `NSCell`'s `formatter`
  and of `control:didFailToFormatString:errorDescription:`; where it is
  silent, Quasar's choices (FRAMEWORKS.md §7e): a formatter answering nil
  shows a string as it is and anything else as the empty string; a
  failed conversion with no delegate method keeps the editing;
  `validateEditing` and values read while editing take only a
  successful conversion without asking the delegate.
- `cocoa/fields.nc`: ending the editing (Return, Tab, resigning) converts
  the text; on failure the delegate's
  `control:didFailToFormatString:errorDescription:` decides (YES: the
  string is the value; NO: the field stays edited with its old value, no
  action, the focus kept).
- Nibs (`cocoa/nibcontrols.nc`): a text field cell's `NSFormatter` is its
  formatter (not a formatter: it fails); a number as a text field cell's
  `NSContents` is its value (anything but a string, an image or that
  fails).
- SDK: `formatter` in `AppKit/NSCell.h` and `NSControl.h`,
  `control:didFailToFormatString:errorDescription:` in
  `NSControlTextEditingDelegate`.
- Tests: `formatters.m` checks the value shown, strings converted or
  kept, a formatter set on a string value, a formatter answering nil,
  the refusal of a non-formatter, a copied cell, then edits three fields
  by `formatters.script` (a number taken on Return with the action; an
  invalid string refused on Return, Tab and a click elsewhere while the
  value stays; "keep" taken by the delegate; the editing string of a
  program's `NSFormatter` subclass, its refusal of lower case without a
  delegate; a field that keeps the editing). It has no snapshots: what
  changes is text, which `fields.m`'s snapshots already draw.
  `test_nibcoder` (321): the fields nib's formatter is its cell's and
  control's; a number as `NSContents` shown through the formatter; a
  colour as `NSContents` and as `NSFormatter` refused.
- The studied nibs (expected/standins-material.txt): no count changes
  (28 of 52; 34 with stand-ins). VLC's `Open` gets past its numbers and
  10.4 formatters and stops at a binding that needs File's Owner;
  `SimplePreferences` gets past its numbers and stops at its 10.0
  formatters (A13a).
- Mutants: 14 over `control.nc` and `fields.nc` against `formatters.m`
  and 3 over the nib code against `test_nibcoder`, all caught.
- Suites: unit (`test_nibcoder` 321), SDK (352), Foundation, AppKit (379
  with `formatters.m`'s five builds), nib (97) pass.
- Not done (planned): `isPartialStringValid:...` while typing, attributed
  strings from formatters, the error sheet; the 10.0 formatter behaviour
  (AD-16 option 3).

**A13c, the slider, stepper and segmented cells (2026-12-30).**
- `cocoa/cells.nc` (new): `NSSliderCell`, `NSStepperCell` and
  `NSSegmentedCell`, `NSActionCell` subclasses holding what A6b kept in
  the controls (the slider's range, tick marks, alternate increment and
  orientation; the stepper's range, increment, wrapping and autorepeat;
  the segments and tracking mode), written from AppKit's documentation
  of the three classes. A slider or stepper cell clamps its value (every
  value setter comes to `setObjectValue:` by message, which these cells
  override); a copied segmented cell has its own segments.
- `cocoa/fields.nc`: `NSSlider`, `NSStepper` and `NSSegmentedControl`
  have these cells (+cellClass); their accessors are the cell's, sent by
  message, and their tracking, keys and drawing ask the cell by message,
  so a program's subclass of a cell has its state methods' overrides
  reached. Each control keeps only its tracking state. Drawing stays the
  controls': the cells' drawing methods are not provided (A6's "not
  done"), so a subclass that overrides drawing is not reached.
- Nibs (`cocoa/nibcontrols.nc`): the three cells are objects decoded by
  `NSCell`'s `-initWithCoder:` with the keys A9c2 read for their
  controls; a slider, stepper or segmented control whose cell is of
  another class fails by name. An application's subclass of them is
  stood in. A cell referenced twice is one object (A9c2 refused it as an
  owned entry); two controls sharing one cell share the object, its
  control view the last (Apple's documentation does not describe
  sharing).
- Beyond the plan: `NSStepperCell` came with the other two (the same
  change; after A13a VLC's `SyncTracks` stopped at a subclass of it).
- SDK: `AppKit/NSSliderCell.h`, `NSStepperCell.h`, `NSSegmentedCell.h`
  (`NSSegmentSwitchTracking` moved there); `NSSlider.h`, `NSStepper.h`,
  `NSSegmentedControl.h` include them. AppKit exports 305 symbols.
- Tests: `cells.m` checks the controls' cells and their classes, the
  values clamped, a string value, tick marks, the cells' exceptions, a
  copied segmented cell, selection by tag and a control subclass's
  +cellClass, then by `cells.script` a program's subclass of each cell: a
  slider cell claiming 5 tick marks with values on them only (a click and
  the right arrow move to tick marks, its `setObjectValue:` override
  logged), a stepper cell whose increment is 5, a segmented cell that
  disables its middle segment (a click on it does nothing) and logs
  `setSelected:forSegment:`. No snapshots, as planned for `controls.m`
  and `fields.m` (unchanged, their snapshots included). `test_nibcoder`
  (321): the owned-cell refusals that no longer apply became checks of a
  cell referenced twice and a shared cell; a slider with a button cell
  fails by its new reason.
- The studied nibs (expected/standins-material.txt): with stand-ins 39
  of 52 load (34 before): VLC's `DetachedVideoWindow`, `MainWindow`,
  `MediaInfo`, `SyncTracks` and `VLCFullScreenPanel`; `AudioEffects` and
  `VideoEffects` now stop at `VLCHUDPopUpButtonCell` (a subclass of
  `NSPopUpButtonCell`, which Quasar's pop-up button still reads itself).
  Without stand-ins 28 of 52, unchanged.
- Mutants: 18 over `cells.nc` and `fields.nc` against `cells.m` and 3
  over the nib code against `test_nibcoder`, all caught.
- Suites: unit (`test_nibcoder` 321, `test_frameworks` 599), SDK (355),
  Foundation, AppKit (389 with `cells.m`'s builds), nib (97) pass.
- Not done (planned): the cells' drawing methods, `knobThickness`,
  circular sliders, segment menus and tool tips; `NSPopUpButtonCell` as
  a class (what stops `AudioEffects` and `VideoEffects` now).

**A13d, the material surveyed again; A13 closed (2026-12-30).**
- AD-16 chose to correct the formatter decoding, give cells their
  formatter and make the slider and segmented cells classes. All three
  are done, tested and decoded from the material (A13a–A13c, with
  `NSStepperCell` beyond the plan). Over A13 the nibs that load as they
  are stayed at 28 of 52 (the nibs these parts reach also use the
  applications' own classes); with stand-ins they went from 34 to 39
  (VLC's `DetachedVideoWindow`, `MainWindow`, `MediaInfo`, `SyncTracks`,
  `VLCFullScreenPanel`). A13a also corrected a defect: 10.0 formatters
  were decoded as 10.4 ones.
- What stops the 13 nibs that still do not load with stand-ins, first
  stop each (expected/standins*.txt): formatters of the 10.0 behaviour 3
  (Cyberduck's `Bookmark`, VLC's `ConvertAndSave`, `SimplePreferences`);
  subclasses of `NSPopUpButtonCell` 2 (VLC's `AudioEffects`,
  `VideoEffects`: Quasar's pop-up button reads its cell's entry, A9c3,
  so there is no cell class to subclass); `WebView` 2 (VLC's `Help`,
  Sparkle 1.16.0's `SUUpdateAlert`; WebKit); and once each `NSToolbar`
  (`LogMessageWindow`), `NSComboBox` (`StreamOutput`), `NSFontManager`
  (`VLCStatusBarIconMainMenu`), a help anchor (Cyberduck's `Info`), a
  binding to File's Owner that needs the real owner (VLC's `Open`, past
  its numbers and formatters since A13b) and an `NSButtonFlags` bit
  Quasar does not read (Breakpad's `Breakpad`). Loading as they are, 24
  do not load; 18 of them stop first at the applications' own classes
  (`CDListView` 3, three window classes, `VLCHUDTextFieldCell` 2,
  `VLCHUDSegmentedCell` 2 and the others in expected/loading*.txt), the
  other 6 at `WebView` 2, `NSToolbar`, `NSComboBox`, `NSFontManager` and
  a 10.0 formatter.
- Options after A13 (not started, planned; no milestone after A13 is
  set): (1) `NSPopUpButtonCell` as a class, as A13c did for the slider
  and segmented cells (2 nibs; the same change to A9c3's pop-up button);
  (2) the 10.0 formatter behaviour (3 nibs; format strings such as
  `#,##0.###` and the `NS.*` keys, in Foundation's formatter, F7b);
  (3) `NSComboBox` and `NSToolbar` (one nib each); (4) `NSFontManager`,
  help anchors, WebKit, and the binding that needs File's Owner (left
  out: outside §2, a web engine, or the application's own object).
  Recommended: (1), which reaches the most nibs for the least new
  surface, then (2).
- Mutants were run for each part (A13a–A13c records: 4, 17 and 21), all
  caught; no code changed in A13d.
- Suites at the close: unit (`test_nibcoder` 321, `test_frameworks`
  599), SDK (355), Foundation (449), AppKit (389), nib (97 with the
  material) pass (fdf7a13).
- Quasar still runs no general macOS application: the nibs load as
  interfaces for stand-in owners; the applications' code (VLC needs
  libvlc, Cyberduck Java) does not run here.
