# Framework compatibility (Phase 6)

Status: **initial subsets**. Quasar serves small, tested parts of
CoreFoundation, Foundation, CoreGraphics and AppKit to x86_64 Mach-O
programs under `quasar run`: C-callable APIs, and Foundation's basic
classes (`NSString`, `NSNumber`, `NSArray`, `NSDictionary`, `NSData`,
`NSException`, `NSInvocation` and a few more; §5a) on the Objective-C
runtime (OBJC_RUNTIME.md §7, milestone O5). AppKit's classes
(`NSWindow` and the rest) are not available. No Apple code, header, binary or asset is used. Everything
here is written in NovaC from Apple's public API documentation and checked
against the behaviour that documentation describes.

This does **not** mean Quasar runs macOS applications. A program that uses
only the functions listed below, plus the libSystem subset (LOADING.md,
RUNTIME.md), can run. Real applications use Objective-C, AppKit classes and
many more functions.

## 1. Frameworks and install names

A program's `LC_LOAD_DYLIB` commands name frameworks by install name. The
loader (`loader/image.nc`) maps these five names to Quasar's own code
(`libraries/frameworks.nc`). Apple's binaries are never looked for or
loaded.

| Framework | Install name | Symbols |
|---|---|---|
| CoreFoundation | `/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation` | 127 |
| Foundation | `/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation` | 50 (14 functions, 16 classes and their metaclasses, 4 exception names), and re-exports CoreFoundation |
| CoreGraphics | `/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics` | 80 |
| AppKit | `/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit` | 1 |
| ImageIO | `/System/Library/Frameworks/ImageIO.framework/Versions/A/ImageIO` | 21 (§6a) |

- Any other framework is refused with status 5, and the message lists the
  five served frameworks.
- Two-level binds resolve in the named framework. A program linked only
  against Foundation can use CoreFoundation's functions, as on macOS,
  because Foundation re-exports CoreFoundation.
- Flat-namespace lookups search the five frameworks after the libSystem
  subset.
- An import Quasar lacks is reported with every other missing import, and
  the program does not start (status 5). `quasar deps PROGRAM` lists each
  import with the framework that serves it, or `MISSING`.

## 2. Object model

CoreFoundation objects are heap blocks with a 16-byte header:

| Offset | Field |
|---|---|
| 0 | `isa`: the address of a per-type class word |
| 8 | flags (32 bits): bit 0 "heap" (freed on last release), bit 1 "mutable"; strings use 0x10 for UTF-16 storage |
| 12 | retain count (32 bits, updated atomically) |

- The string class word is exported as `___CFConstantStringClassReference`,
  so clang's `CFSTR("...")` constants work as-is. clang lays them out as
  `{isa, flags, chars, length}`. Their flags have bit 0 clear, so they are
  immortal: retain and release do nothing.
- Each type registers its finalize, equality, hash and description
  operations (`libraries/cf/base.nc`). `CFEqual`, `CFHash` and
  `CFCopyDescription` dispatch through them, so they work across types.
- `CFRetain` and `CFRelease` reject NULL and objects that are not
  CoreFoundation objects. An over-release stops the program with a message
  and SIGABRT (status 134), as CoreFoundation does on macOS.
- Allocators: all four exported allocators (`kCFAllocatorDefault`,
  `kCFAllocatorSystemDefault`, `kCFAllocatorMalloc`, `kCFAllocatorNull`)
  are accepted wherever an allocator is taken. Objects always come from
  `malloc`. Custom allocators (`CFAllocatorCreate`) are not available.
- Type IDs are Quasar's own small numbers. Programs must compare them with
  the `...GetTypeID()` functions, which is what Apple documents; their
  values differ from macOS.

## 3. CoreFoundation types

| Type | Functions |
|---|---|
| base | `CFRetain` `CFRelease` `CFGetRetainCount` `CFGetTypeID` `CFEqual` `CFHash` `CFCopyDescription` `CFCopyTypeIDDescription` `CFShow` `CFGetAllocator` `CFAllocatorGetTypeID` `CFAllocatorGetDefault` `CFAllocatorAllocate` `CFAllocatorReallocate` `CFAllocatorDeallocate` `CFAbsoluteTimeGetCurrent`; the allocator and callback constants; `kCFAbsoluteTimeIntervalSince1970`/`1904` |
| CFString | `CFStringGetTypeID` `CFStringCreateWithCString` `CFStringCreateWithBytes` `CFStringCreateWithCharacters` `CFStringCreateCopy` `CFStringCreateWithSubstring` `CFStringCreateMutable` `CFStringCreateMutableCopy` `CFStringGetLength` `CFStringGetCharacterAtIndex` `CFStringGetCharacters` `CFStringGetCString` `CFStringGetCStringPtr` `CFStringGetMaximumSizeForEncoding` `CFStringGetSystemEncoding` `CFStringIsEncodingAvailable` `CFStringCompare` `CFStringHasPrefix` `CFStringHasSuffix` `CFStringFind` `CFStringAppend` `CFStringAppendCString` `CFStringAppendCharacters` `CFStringInsert` `CFStringDelete` `CFStringReplaceAll` `CFStringUppercase` `CFStringLowercase` `CFStringCapitalize` `CFStringNormalize` `CFStringFold` `CFStringTrim` `CFStringTrimWhitespace` `CFStringFindCharacterFromSet` `CFStringGetIntValue` `CFStringGetDoubleValue` `CFStringCreateWithFormat` `CFStringCreateWithFormatAndArguments` `CFStringAppendFormat` `CFStringAppendFormatAndArguments` `CFStringCreateArrayBySeparatingStrings` `CFStringCreateByCombiningStrings` `__CFStringMakeConstantString` |
| CFNumber, CFBoolean, CFNull | `CFNumberGetTypeID` `CFNumberCreate` `CFNumberGetType` `CFNumberGetByteSize` `CFNumberIsFloatType` `CFNumberGetValue` `CFNumberCompare` `CFBooleanGetTypeID` `CFBooleanGetValue` `CFNullGetTypeID` `kCFBooleanTrue` `kCFBooleanFalse` `kCFNull` |
| CFData | `CFDataGetTypeID` `CFDataCreate` `CFDataCreateCopy` `CFDataCreateMutable` `CFDataCreateMutableCopy` `CFDataGetLength` `CFDataGetBytePtr` `CFDataGetMutableBytePtr` `CFDataGetBytes` `CFDataAppendBytes` `CFDataSetLength` `CFDataIncreaseLength` |
| CFArray | `CFArrayGetTypeID` `CFArrayCreate` `CFArrayCreateCopy` `CFArrayCreateMutable` `CFArrayCreateMutableCopy` `CFArrayGetCount` `CFArrayGetValueAtIndex` `CFArrayGetValues` `CFArrayContainsValue` `CFArrayGetFirstIndexOfValue` `CFArrayGetLastIndexOfValue` `CFArrayGetCountOfValue` `CFArrayAppendValue` `CFArrayInsertValueAtIndex` `CFArraySetValueAtIndex` `CFArrayRemoveValueAtIndex` `CFArrayRemoveAllValues` `CFArrayExchangeValuesAtIndices` `CFArrayAppendArray` `CFArrayApplyFunction` `CFArraySortValues` |
| CFDictionary | `CFDictionaryGetTypeID` `CFDictionaryCreate` `CFDictionaryCreateMutable` `CFDictionaryCreateCopy` `CFDictionaryCreateMutableCopy` `CFDictionaryGetCount` `CFDictionaryGetValue` `CFDictionaryGetValueIfPresent` `CFDictionaryContainsKey` `CFDictionaryContainsValue` `CFDictionaryAddValue` `CFDictionarySetValue` `CFDictionaryReplaceValue` `CFDictionaryRemoveValue` `CFDictionaryRemoveAllValues` `CFDictionaryGetKeysAndValues` `CFDictionaryApplyFunction` |

Behaviour and limits:

- **Strings** are stored as UTF-16, like CoreFoundation's model.
  - Encodings: UTF-8, ASCII, ISO Latin-1, UTF-16 (host order, with or
    without a BOM on input), UTF-16BE and UTF-16LE. MacRoman is accepted
    for ASCII text only. Other encodings are refused: create functions
    return NULL and `CFStringIsEncodingAvailable` returns false.
  - Invalid input (bad UTF-8, a character the target encoding cannot hold)
    makes a create function return NULL and `CFStringGetCString` return
    false, as documented.
  - Comparison options: case-insensitive (1), backwards (4) and anchored
    (8). Others (numeric, localized, diacritic-insensitive and so on) are
    ignored with a one-time warning. Case-insensitive comparison uses
    Unicode's simple case folding of each UTF-16 unit (so "ß" does not
    equal "ss"); comparison is by UTF-16 code unit, not locale-aware.
  - Since F1d: `CFStringUppercase`, `CFStringLowercase` and
    `CFStringCapitalize` apply Unicode's full case mappings for the root
    locale (Final_Sigma included; the locale argument is not used);
    `CFStringNormalize` gives forms D, KD, C and KC; `CFStringFold`
    applies case (full folding), diacritic and width (U+FF00–U+FFEF)
    options; `CFStringTrim`, `CFStringTrimWhitespace` and
    `CFStringFindCharacterFromSet` (surrogate pairs found as one
    character).
  - `CFStringFind` returns `{kCFNotFound, 0}` when nothing is found.
  - `CFStringGetCStringPtr` returns a pointer only for ASCII-stored
    strings asked for in a compatible encoding; otherwise NULL, which the
    documentation allows.
- **Collections** use the callbacks passed to them. NULL callbacks mean
  pointer identity, as documented. `kCFTypeArrayCallBacks` and the
  dictionary callbacks retain, release, compare and hash with the CF
  functions. `CFArraySortValues` is a stable merge sort.
  Dictionaries keep insertion order internally. Their order is not part of
  the API, so programs must not rely on it.
- **Numbers** keep integers as 64-bit and floating-point numbers as
  double. `CFNumberGetValue` returns false when the conversion is lossy
  (out of range, or a fraction lost), and still stores the converted
  value, as documented. `CFNumberCompare` compares integer and floating
  values numerically.
- **Descriptions** (`CFCopyDescription`, `CFShow`, `%@`) follow the
  property-list style used by CoreFoundation: arrays as `( ... )`,
  dictionaries as `{ key = value; }` with string keys sorted, data as
  `<0102 ...>`, booleans as `true`/`false`, and null as `<null>`. The exact
  text of descriptions is not specified by Apple and is not guaranteed to
  match macOS character for character.
- **Sets and bags** (FOUNDATION.md F1): `CFSet` and `CFBag` (17
  functions each, `kCFTypeSetCallBacks`, `kCFCopyStringSetCallBacks` and
  the bag forms) share the dictionary's hash table; a bag counts each
  value's occurrences, and `CFBagGetCount` is their total. Values come
  back in insertion order, an order Apple does not document.
- **Character sets** (FOUNDATION.md F1): `CFCharacterSet` (21 functions),
  sorted ranges of code points. The 15 predefined sets are made on first
  use from the Unicode Character Database 15.1 by the definitions Apple
  documents for `NSCharacterSet` (`libraries/cf/charset.nc` lists them);
  they are shared and immortal. The bitmap representation is the
  documented one (8192 bytes for plane 0, then a plane byte and 8192 bytes
  per other plane).
- **Errors and UUIDs** (FOUNDATION.md F1): `CFError` (9 functions and
  the 11 `kCFError...` constants, whose strings are NSError's: the domain
  `kCFErrorDomainPOSIX` is "NSPOSIXErrorDomain"), toll-free bridged with
  `NSError`; `CFUUID` (8 functions: random version 4 UUIDs, bytes,
  uppercase strings, shared constants).
- **Empty literals:** `__NSArray0__` and `__NSDictionary0__`, cells
  holding an immortal empty array and dictionary, which clang's `@[]` and
  `@{}` load when targeting macOS 11 and later.
- **Dates and time zones (F2a):** `CFDate` (5 functions) and
  `CFTimeZone` (17 symbols: TZif files from the host's tzdata, POSIX
  `TZ` rules, the system and default zones, offsets, abbreviations,
  daylight saving time and its transitions; FOUNDATION.md §7, F2a).
- **Calendars (F2b):** `CFCalendar` (12 functions and the Gregorian and
  ISO 8601 identifiers; not the variadic compose, decompose, add and
  difference functions).
- **Locales (F2c):** `CFLocale` (14 functions and 15 keys): identifiers
  canonicalized as Unicode TR35 writes them, their parts, the current
  locale from `LC_ALL`, `LC_MESSAGES` and `LANG`, preferred languages from
  `LANGUAGE`. Every locale's data (separators, quotation marks,
  calendar) is `en_US_POSIX`'s; only the measurement system follows the
  region (FOUNDATION.md FD-6).
- **URLs (F3a):** `CFURL` (31 functions): RFC 3986 parsing and
  resolution, the parts of a URL, path edits, file system paths (POSIX
  style only) and percent escapes (FOUNDATION.md §7, F3a).
- **Bundles (F3c, F4e):** `CFBundle` (19 functions): the main bundle, bundles
  for other directories, the information dictionary from `Info.plist`
  (any property-list format since F4a), resources by name, type,
  subdirectory and `.lproj`, and (F4e) localized strings from `.strings`
  tables in the localization chosen from the user's languages, with the
  `CFCopyLocalizedString` macros (FOUNDATION.md §7, F3c, F4e). No code loading.
- **Property lists (F4a):** `CFPropertyList` (6 functions):
  `CFPropertyListCreateWithData` (XML, binary and OpenStep, with the three
  mutability options), `CFPropertyListCreateData` (XML and binary),
  `CFPropertyListIsValid`, `CFPropertyListCreateDeepCopy`, and the older
  `CFPropertyListCreateFromXMLData` and `CFPropertyListCreateXMLData`
  (FOUNDATION.md §7, F4a). The stream functions are planned.
- **Preferences (F4c):** `CFPreferences` (14 functions and the six
  `kCFPreferences...` constants): application values with suites and the
  global domain, values of one domain, synchronizing, key lists. The
  current user's domains are binary property lists in FD-4's
  `Preferences` directory (`ByHost/` for the current host), read again
  when another process changes them and merged under a lock when
  written; any user's and other users' domains are kept in memory only
  (FOUNDATION.md §7, F4c). `CFPreferencesCopyApplicationList` is not
  provided.
- **CFRunLoop** (`CFRunLoop.h`): run loops, modes and common modes,
  timers (with handler blocks), version-0 sources, observers,
  `CFRunLoopPerformBlock`; the main run loop runs the main dispatch
  queue (FOUNDATION.md §7, F5b). Version-1 (Mach port) sources are not
  supported. The run loop waits with `poll` on an eventfd and on the
  descriptors of its `CFFileDescriptor` sources (APPKIT.md A1).
- **CFFileDescriptor** (`CFFileDescriptor.h`, APPKIT.md A1): creating,
  the native descriptor, the context (retained and released), enabling
  and disabling the read and write callback types, invalidation (closing
  the descriptor when asked), and run-loop sources. A callback type is
  disabled after its callout, as Apple documents. Quasar's choices: each
  `CFFileDescriptorCreateRunLoopSource` makes a new source; a negative
  descriptor gives NULL with a warning; a descriptor closed while
  enabled is reported once and its callbacks are disabled.
- **Not available:** `CFMachPort`, `CFTree`, `CFAttributedString`,
  `CFNumberFormatter`, `CFStream`,
  `CFNotificationCenter` (toll-free bridging is in §5a).

## 4. Format strings

`CFStringCreateWithFormat`, `CFStringAppendFormat`, `NSLog` and their
`va_list` forms share one engine (`libraries/cf/format.nc`).

- `%@` inserts the description of a CF object (`(null)` for NULL).
- `%C` takes a UTF-16 unit and `%S` a NUL-terminated UTF-16 string.
- `%p` prints `0x...`. NULL prints `0x0`, which is macOS's output.
- Other conversions (`d i u o x X c s f F e E g G a A %`), with flags,
  width, precision, `*` and the length modifiers `hh h l ll q z t j`, are
  formatted by glibc's `snprintf` one conversion at a time. The argument is
  narrowed to its length modifier first, so `%hhd` of 300 prints 44.
- Not supported, with a one-time warning: positional arguments (`%1$@`),
  `%n` and `%L` (long double). The conversion is copied to the output
  as-is.
- The variadic entry points are a small assembly trampoline in a
  kernel-mode NovaC module (`libraries/variadic.nc`). It saves the
  argument registers in the SysV `va_list` layout and calls the
  `va_list` form. NovaC cannot define C-variadic functions
  (LANGUAGE_DECISIONS.md LD-002).

**Known difference:** a guest's `printf("%p", NULL)` is glibc's
`printf`, bound directly (LOADING.md), and prints `(nil)` instead of
macOS's `0x0`. The CF/Foundation format functions print `0x0`.

## 5a. Foundation's classes

OBJC_RUNTIME.md §7.5 (O5) has the full record. In short:

- The classes are toll-free bridged: each CoreFoundation type's class
  word is an Objective-C class (`__NSCFString`, `__NSCFNumber`,
  `__NSCFBoolean`, `NSNull`, `__NSCFArray`, `__NSCFDictionary`,
  `__NSCFData`, `__NSCFType`), so a CF object answers messages, and
  `NSString`, `NSArray` and the others make CF objects. CF functions
  accept Objective-C objects and send them `retain`, `release`,
  `isEqual:`, `hash` and `description`; `%@` in formats and `NSLog`
  prints an object's `-description`.
- Exported classes: `NSString`, `NSMutableString`, `NSValue`, `NSNumber`,
  `NSNull`, `NSArray`, `NSMutableArray`, `NSDictionary`,
  `NSMutableDictionary`, `NSData`, `NSMutableData`, `NSEnumerator`,
  `NSException`, `NSAutoreleasePool`, `NSMethodSignature`,
  `NSInvocation`, and from F1 `NSSet`, `NSMutableSet`, `NSCountedSet`
  (bridged with `CFSet`, and in Quasar `NSCountedSet` with `CFBag`),
  `NSOrderedSet`, `NSMutableOrderedSet`, `NSIndexSet` and
  `NSMutableIndexSet`, `NSCharacterSet` and `NSMutableCharacterSet`
  (bridged with `CFCharacterSet`), `NSError` (bridged with `CFError`),
  `NSUUID`, `NSSortDescriptor`, (F1d) `NSScanner` and (F2a) `NSDate` and
  `NSTimeZone` (bridged with `CFDate` and `CFTimeZone`), (F2b) `NSCalendar`
  (bridged with `CFCalendar`), `NSDateComponents`, `NSDateInterval`,
  `NSFormatter` and `NSISO8601DateFormatter`, (F2c) `NSLocale` (bridged
  with `CFLocale`), (F2d) `NSProcessInfo`, (F3a) `NSURL` (bridged with
  `CFURL`), `NSURLComponents` and `NSURLQueryItem`, (F3b) `NSFileManager`,
  `NSDirectoryEnumerator` and `NSFileHandle` (with `NSData` and `NSString`
  reading and writing files and file URLs), (F3c) `NSBundle` (with (F4e) `NSLocalizedString`), (F4a)
  `NSPropertyListSerialization` (with `NSDictionary` and `NSArray`
  reading property-list files and writing them as XML), (F4b)
  `NSJSONSerialization`, (F4c) `NSUserDefaults`, (F4d) `NSCoder`, `NSKeyedArchiver` and
  `NSKeyedUnarchiver` (FOUNDATION.md FD-8, §7 F4d), with `NSValue` holding structures
  (`NSRange`, `NSPoint`, `NSSize`, `NSRect`, pointers, any C type whose
  encoding can be sized) and the error domains and keys; the exception
  names `NSInvalidArgumentException`,
  `NSRangeException`, `NSGenericException`,
  `NSInternalInconsistencyException` and `NSFileHandleOperationException`;
  the file attribute keys (`NSFileType`, `NSFileSize` ...).
- Literals (`@"..."`, `@42`, `@[]`, `@{}`), subscripting, `for ... in`,
  block enumeration and sorting, and forwarding through
  `-forwardInvocation:` work.
- Differences: one class serves both an immutable and a mutable
  collection (so messages say `__NSCFArray`), `%@` of a CF boolean
  prints `true` (`-description` of `@YES` is `1`). Foundation's
  exceptions can be caught with `@try`/`@catch` (O6).
- The rest of Foundation (run loops, KVC/KVO, formatters, ...) is planned in
  FOUNDATION.md, milestones F1–F8.

## 5. Foundation (C functions)

| Function | Behaviour |
|---|---|
| `NSLog`, `NSLogv` | one line on standard error: `YYYY-MM-DD HH:MM:SS.mmm program[pid:tid] message`, with a newline added if missing |
| `NSHomeDirectory` | `$HOME`, else the password database |
| `NSTemporaryDirectory` | `$TMPDIR` with a trailing `/`, else `/tmp/` |
| `NSUserName`, `NSFullUserName` | the password database (full name: GECOS up to the first comma) |
| `NSSearchPathForDirectoriesInDomains` | macOS directory names (`/Library/Caches`, `~/Documents`, ...) for the user, local and system domains; `~` expanded on request. The user's Library directories are under the configured `library` (default `<prefix>/Library`, FOUNDATION.md FD-4), always as absolute paths |
| `NSUnionRange`, `NSIntersectionRange` | as documented; disjoint ranges intersect to `{0, 0}` |
| `NSPageSize`, `NSLogPageSize`, `NSRoundUpToMultipleOfPageSize`, `NSRoundDownToMultipleOfPageSize`, `NSRealMemoryAvailable` | from the host |

- Strings returned by these functions are cached and immortal. They are
  CFStrings, which is what toll-free bridged `NSString *` values are on
  macOS.
- Search paths are macOS-style paths, except the user's Library (FD-4).
  They do not exist on a Linux host unless a program creates them. Paths
  a program builds by hand (`$HOME/Library`, `/Users/...`) are not
  translated.
- The `NSRange` helpers that are inline functions in the headers
  (`NSMakeRange`, `NSMaxRange`, `NSLocationInRange`, `NSEqualRanges`) are
  provided by Quasar's header, not exported.
- The Objective-C classes are in §5a; the rest of Foundation is planned
  in FOUNDATION.md.

## 6. CoreGraphics

**Geometry** (44 symbols): all `CGRect*` queries and operations
(standardize, intersection, union, offset, inset, integral, divide,
contains, intersects, null, empty and infinite tests), point and size
equality, every `CGAffineTransform*` constructor and operation, the
point/size/rect apply functions, and the constants `CGRectZero`,
`CGPointZero`, `CGSizeZero`, `CGRectNull`, `CGRectInfinite` and
`CGAffineTransformIdentity`. `CGRectMake`, `CGPointMake`, `CGSizeMake`
and `CGPointEqualToPoint`'s relatives that are header inlines on macOS
are inlines in Quasar's headers too. Touching rectangles do not intersect:
their intersection is `CGRectNull`.

**Drawing** is cairo's (docs/APPKIT.md AD-2): `quasar` opens
libcairo.so.2 with `dlopen` when the first bitmap context is made
(`QUASAR_CAIRO_LIBRARY` names another file). Without it
`CGBitmapContextCreate` returns NULL with a warning naming the package,
and `quasar doctor` warns; the rest of CoreGraphics works.

**Colour spaces and colours** (46 symbols): device RGB, gray and CMYK
spaces, and spaces by name (`kCGColorSpaceSRGB`, `GenericRGB`,
`GenericRGBLinear`, `LinearSRGB`, `ExtendedSRGB`, `DisplayP3`,
`GenericGray`, `GenericGrayGamma2_2`, `LinearGray`, `GenericCMYK`; other
names give NULL). There is no colour management: every RGB space is
drawn as device RGB, every gray space as device gray, and CMYK is
converted as r = (1 − c)(1 − k). `CGColor`: created from a space and
components or the generic constructors, copied (with another alpha),
compared (`CGColorEqualToColor`, `CFEqual`), and the constant colours
`kCGColorWhite`, `kCGColorBlack` and `kCGColorClear`. Components are kept
as given and clamped when drawn. `CGGradient` from components or a
`CFArray` of `CGColor`s, with locations or evenly spread.

**Paths** (33 symbols): `CGPath` and `CGMutablePath`: moves, lines,
quadratic and cubic curves, closing, rectangles, ellipses, arcs
(`AddArc`, `AddRelativeArc`, `AddArcToPoint`), rounded rectangles, other
paths, each through an optional transform; copies (transformed,
mutable), equality, `IsEmpty`, `IsRect`, the current point, both bounding
boxes (with control points, and the curves' own extent),
`ContainsPoint` (winding or even-odd) and `CGPathApply`. Shapes are
stored as the elements `CGPathApply` reports: a rectangle as a move,
three lines and a close; ellipses and arcs as cubic curves of at most a
quarter turn. A line or curve without a current point is refused with a
warning ("no current point"), as on macOS; changing an immutable path is
refused with a warning; rounded-rectangle corners that do not fit give
NULL (macOS stops the program). `CGPathCreateCopyByStrokingPath` and
`CGPathCreateCopyByDashingPath` are not provided.

**Bitmap contexts** (88 symbols): drawing into caller-provided or
Quasar-allocated memory.

- Pixel formats: 8 bits per component only.
  - RGB: 32 bits per pixel; alpha premultiplied first or last, or skip
    first or last; default or 32-bit big- or little-endian byte order.
  - Gray: 8 bits per pixel, no alpha.

  Other combinations (CMYK among them) print a warning and
  `CGBitmapContextCreate` returns NULL, which is documented behaviour
  for unsupported parameters. Premultiplied or skipped alpha first in
  32-bit little-endian order is cairo's own layout and is drawn in
  place; the others are drawn through a copy around each call.
- The graphics state, saved and restored whole: the CTM, fill and stroke
  colours (RGB, gray, CMYK, `CGColor`, or components in the current
  colour space), the global alpha, antialiasing (on by default), line
  width, cap, join, miter limit, dash, flatness and the clip.
- The current path (`CGContextMoveToPoint` ... `CGContextAddPath`): points
  go through the CTM as they are added; `CopyPath`, the current point
  and the bounding box are given in the user space of the moment;
  `PathContainsPoint` for every drawing mode. Filling, stroking,
  `DrawPath` and clipping empty it.
- Filling (winding and even-odd), stroking (`StrokePath`, `StrokeRect`,
  `StrokeRectWithWidth`, `StrokeEllipseInRect`, `StrokeLineSegments`),
  `FillRect(s)`, `FillEllipseInRect`, `ClearRect`. A line width of 0
  draws one device pixel; negative widths are ignored; negative or
  all-zero dash lengths are refused with a warning.
- Clipping to the current path (winding or even-odd), to rectangles;
  `GetClipBoundingBox`.
- Linear and radial gradients, within the clip, with the global alpha,
  extended before the start and after the end as asked. A radial
  gradient extended on one side only is exact when one circle contains
  the other.
- Differences from macOS: antialiased edges are cairo's coverage; with
  antialiasing off a pixel is covered when its centre is inside;
  partly transparent colours may differ by one 8-bit step (pixman
  reduces the colour to 8 bits first).
- Images: `CGBitmapContextCreateImage` copies the bitmap (later drawing
  does not change the image), in the context's own format;
  `CGContextDrawImage` draws an image upright in a rectangle, within the
  clip and with the global alpha; `CGContextSet/GetInterpolationQuality`
  choose cairo's filter (None, or an image that should not interpolate:
  the nearest pixel; Low: bilinear; Default and Medium: good; High: best).
- Blend modes (`CGContextSetBlendMode`, part of the saved state) are
  cairo's operators, for every mode but `kCGBlendModePlusDarker` (refused
  with a warning, the mode unchanged); `PlusLighter` is cairo's ADD.
  Fills, strokes, gradients, images and layers use the mode;
  `ClearRect` does not. The Porter-Duff modes that cairo treats as
  unbounded (`SourceIn`, `SourceOut`, `DestinationIn`,
  `DestinationAtop`) also change the destination outside the shape,
  within the clip; whether macOS does the same is not checked.
- Shadows (`CGContextSetShadow`: black at a third; `SetShadowWithColor`;
  a NULL colour turns them off; part of the saved state): the operation
  is drawn on a transparent surface the size of the context, within the
  clip; its alpha, times the shadow colour, is blurred and composited at
  the offset (base space, y up) under the drawing, both with the blend
  mode and within the clip. The blur is three box blurs approximating a
  Gaussian of standard deviation blur / 2; the exact falloff of macOS's
  blur is not matched.
- Transparency layers (`CGContextBeginTransparencyLayer`,
  `...WithRect`, which also clips to the rectangle, and
  `CGContextEndTransparencyLayer`): Begin saves the state and draws on a
  new transparent surface with full alpha, no shadow and the normal
  blend mode; End restores the state and composites the layer with the
  alpha, shadow, blend mode and clip of that state. Layers nest; an End
  without a Begin is ignored with a warning; layers still open when the
  context is freed are dropped. The bitmap's memory, and
  `CGBitmapContextCreateImage`, do not see a layer until it ends.
- Not available yet: text (A3), patterns, image masks, PDF contexts,
  `CGLayer`, displays and windows (`CGDisplay`, `CGWindow`, `CGEvent`).

**Images and data providers** (26 symbols): `CGDataProvider` from bytes
(the caller's, with an optional release callback called when the
provider is freed), a `CFData`, a file URL or a file name (the file is
read whole when the provider is made; a missing file gives NULL), and
`CGDataProviderCopyData`. `CGImageCreate` takes 8 bits per component:
RGB in 32 bits with alpha premultiplied, not premultiplied or skipped,
first or last, in any 32-bit byte order, or RGB in 24 bits without alpha;
gray in 8 bits, or 16 bits with alpha last. The pixels are converted once
to cairo's premultiplied format when the image is made. Other formats
(16-bit or float components, CMYK, indexed) and a provider with too few
bytes give NULL with a warning; a decode array is ignored with a warning.
`CGImageCreateCopy`, `CGImageCreateWithImageInRect` (the rectangle made
integral and cut to the image, rows counted from the top; NULL when
nothing is left), the getters (`GetWidth` ... `GetRenderingIntent`,
`GetDataProvider`), retain and release. Image masks
(`CGImageMaskCreate`, `CGImageCreateWithMask`) are not provided;
`CGImageIsMask` is always false.

## 6a. ImageIO

PNG and JPEG, one image per file (21 symbols). PNG is read and written by
cairo, JPEG by gdk-pixbuf (`libgdk_pixbuf-2.0.so.0`, opened with `dlopen`
when first needed; `QUASAR_PIXBUF_LIBRARY` names another file). Both are
Debian libraries outside Quasar's own code (docs/APPKIT.md AD-2); without
gdk-pixbuf JPEG is refused with a warning naming the package, `quasar
doctor` warns, and PNG still works.

- `CGImageSource` from a `CFData`, a file URL or a data provider (the
  bytes are copied; options are ignored). The type comes from the first
  bytes (`public.png`, `public.jpeg`, or NULL and
  `kCGImageStatusUnknownType` for anything else); the count is 1 for a
  known type. `CreateImageAtIndex` decodes the image the first time it is
  asked for; damaged or truncated data gives NULL and the status
  `kCGImageStatusInvalidData`, never a crash (the validation suite reads
  mutated PNG and JPEG files, VALIDATION.md §5).
  `CopyPropertiesAtIndex` gives `kCGImagePropertyPixelWidth`,
  `PixelHeight` and `HasAlpha` only. Decoded images are 32-bit
  premultiplied (alpha first, little-endian) or, when opaque, with
  skipped alpha.
- `CGImageDestination` to a file URL or a `CFMutableData`, for
  `public.png` or `public.jpeg` (other types give NULL with a warning).
  A destination takes one image; more are ignored with a warning.
  `Finalize` writes it once (false the second time, or when no image was
  added, or the file cannot be written). JPEG is written without alpha:
  partly transparent pixels as composited over black;
  `kCGImageDestinationLossyCompressionQuality` (0 to 1, default 0.9) sets
  the quality.
- `CopyTypeIdentifiers` for both. Other formats (GIF, TIFF, HEIC, ...),
  incremental sources, thumbnails, metadata beyond the three properties
  and animated images are not provided.

## 7. AppKit

Only `NSBeep`. It writes BEL to standard error when that is a terminal.
Every AppKit class, and so every window, menu, view and event, needs a
window-system backend and AppKit's classes over the Objective-C runtime
and Foundation (OBJC_RUNTIME.md §7, O3 and O5, and FOUNDATION.md, both
done). The window-system backend and the classes are planned in
APPKIT.md (milestones A1–A10, not started).
Programs that import any other AppKit symbol are refused with the list of
missing symbols.

## 8. Headers

`quasar/emulator/include/` holds C headers for exactly the functions
above, written for Quasar from the public documentation:

- `CoreFoundation/CoreFoundation.h`, with `CFBase.h`, `CFString.h`,
  `CFArray.h`, `CFDictionary.h`, `CFNumber.h`, `CFData.h`, `CFDate.h`,
  `CFTimeZone.h`, `CFCalendar.h`, `CFLocale.h`, `CFURL.h`, `CFBundle.h`,
  `CFPropertyList.h`, `CFPreferences.h` and the F1 headers;
- `Foundation/Foundation.h`: in C, the functions with `CFStringRef` for
  `NSString *`; in Objective-C, the classes of §5a (`NSString.h`,
  `NSArray.h` and the others) and the functions with `NSString *`;
- `CoreGraphics/CoreGraphics.h`, with `CGGeometry.h`,
  `CGAffineTransform.h`, `CGColorSpace.h`, `CGColor.h`, `CGPath.h`,
  `CGGradient.h`, `CGDataProvider.h`, `CGImage.h` and `CGContext.h`;
- `ImageIO/ImageIO.h`, with `CGImageSource.h`, `CGImageDestination.h` and
  `CGImageProperties.h`;
- `AppKit/AppKit.h`.

The header declares an encoding or option constant only if Quasar
supports it, so unsupported uses fail at compile time. The SDK (SDK.md)
packages these headers with link stubs, libSystem headers and NovaC
bindings, and tests that every declaration is provided.

## 9. Implementation

| Module | Role |
|---|---|
| `libraries/cf/base.nc` | object header, type registry, retain/release, memory and raw-access helpers |
| `libraries/cf/buf.nc` | growable byte buffer used for text |
| `libraries/cf/object.nc` | the base functions, allocators, callback constants, time |
| `libraries/cf/string.nc`, `number.nc`, `data.nc`, `array.nc`, `dictionary.nc` | the types |
| `libraries/cf/format.nc` | the format engine |
| `libraries/variadic.nc` | variadic trampolines (`NSLog`, `CFStringCreateWithFormat`, `CFStringAppendFormat`) |
| `libraries/foundation.nc` | Foundation's C functions |
| `libraries/frameworks.nc` | install names, symbol tables, resolution, re-export |
| `graphics/geometry.nc`, `color.nc`, `path.nc`, `image.nc`, `bitmap.nc` | CoreGraphics |
| `graphics/cairo.nc`, `graphics/pixbuf.nc` | cairo and gdk-pixbuf, opened with `dlopen` |
| `graphics/imageio.nc` | ImageIO |
| `cocoa/appkit.nc` | AppKit |

Each guest-visible function is an `extern "C"` NovaC function named
`quasar_<Symbol>`, called by the guest through the System V ABI, which
Darwin's x86_64 ABI matches. Structs passed by value (`CGRect`, `CGPoint`,
`CGAffineTransform`, `CFRange`) use NovaC's C ABI lowering. This was
checked from C for structs passed in registers, in memory and returned
through a hidden pointer.

## 10. Tests

- `tests/unit/test_frameworks.nc` (77 checks):
  - every listed symbol resolves in its own framework, with no duplicates
    and the leading underscore;
  - re-export, flat lookup, install names, the data/function split;
  - number conversions, including the lossy ones;
  - string encodings, including invalid UTF-8 and refused encodings;
  - comparison options, search, hashing and mutation;
  - retain counts;
  - dictionary growth, replacement and removal.
- `tests/frameworks/run.sh` (`make framework-test`, 17 checks) builds C
  programs with clang and ld64.lld against Quasar's headers and stand-in
  framework libraries. The stand-ins carry the real install names but are
  never run. Each program is built with `LC_DYLD_INFO` and with chained
  fixups. Output is compared with `tests/frameworks/expected/`, which was
  checked by hand against the documented behaviour.
  - `cf-strings`: creation in each encoding, `CFSTR`, comparison and
    search, mutation, number parsing, format strings with every
    conversion class, including stack-passed variadic arguments.
  - `cf-collections`: arrays with callbacks, sorting, dictionaries of 100
    keys, numbers, booleans, data, descriptions, retain counts.
  - `foundation`: `NSLog`, user and directory functions, search paths,
    ranges, page sizes. It is run linked against Foundation only, to check
    the re-export.
  - `graphics`: geometry, transforms, bitmap contexts in several pixel
    formats, blending, clearing, ellipses, a rotated CTM, and the
    unsupported formats.
  - `drawing`: paths, stroking, fill rules, clipping, colours and
    gradients (A2b); `no-cairo` runs with cairo hidden.
  - `effects`: blend modes on known colours (multiply, screen, darken,
    lighten, difference, exclusion, plus lighter, copy, clear,
    destination over, XOR), saved and restored, the refused modes,
    `ClearRect` ignoring them; shadows exact without blur (offset, the
    default colour, global alpha, the clip, a NULL colour, save and
    restore), blurred ones fading with distance; transparency layers
    (overlap at half alpha, one shadow for the layer, the rectangle,
    nesting, the bitmap and its image unchanged until End, a gray
    context, layers left open at release, End without Begin).
  - `images`: data providers, every `CGImageCreate` format and the
    refused ones, drawing images (scaled, nearest pixel, clipped, with
    alpha), sub-images, a context's image; PNG written and read back
    equal (memory, file, data provider), JPEG read back within 12 of 255
    per component, smaller at lower quality; cut and corrupted PNG and
    JPEG data give NULL and `kCGImageStatusInvalidData`; unknown data,
    unknown destination types and an immutable `CFData` are refused.
    `images-nopixbuf` runs with gdk-pixbuf hidden: JPEG is refused with
    the warning, PNG still works.
  - Negative cases:
    - `CFRelease(NULL)` stops with the message and status 134;
    - a program importing `_CFMachPortGetTypeID` is refused (status 5), and
      `quasar deps` marks the import `MISSING`;
    - an Objective-C root class with a class method (`objc-class`) runs
      and exits 42 (the runtime's own tests are `tests/objc/runtime.sh`).
