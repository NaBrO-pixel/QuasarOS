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
loader (`loader/image.nc`) maps these six names to Quasar's own code
(`libraries/frameworks.nc`). Apple's binaries are never looked for or
loaded.

| Framework | Install name | Symbols |
|---|---|---|
| CoreFoundation | `/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation` | 127 |
| Foundation | `/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation` | 50 (14 functions, 16 classes and their metaclasses, 4 exception names), and re-exports CoreFoundation |
| CoreGraphics | `/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics` | 80 |
| AppKit | `/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit` | 36 (§7: `NSBeep`, five classes and their metaclasses, 25 constants) |
| ImageIO | `/System/Library/Frameworks/ImageIO.framework/Versions/A/ImageIO` | 21 (§6a) |
| CoreText | `/System/Library/Frameworks/CoreText.framework/Versions/A/CoreText` | 93 (§6b) |
| CoreServices | `/System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices` | 7 (§5b) |

- Any other framework is refused with status 5, and the message lists the
  six served frameworks.
- Two-level binds resolve in the named framework. A program linked only
  against Foundation can use CoreFoundation's functions, as on macOS,
  because Foundation re-exports CoreFoundation.
- Flat-namespace lookups search the six frameworks after the libSystem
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
- **CFAttributedString** (`CFAttributedString.h`, APPKIT.md A3): the C
  functions over Foundation's `NSAttributedString` (FOUNDATION.md F7c),
  so the two are the same object: creating (with a substring, copies,
  mutable copies), the string and length, attributes at an index with
  their effective and longest effective range, replacing characters and
  attributed strings, setting (adding, or replacing with
  `clearOtherAttributes`), setting and removing one attribute, and
  `Begin`/`EndEditing` (no effect). Out-of-range arguments raise
  `NSRangeException`, as Foundation's methods do.
  `CFAttributedStringGetMutableString` and `GetTypeID` are not provided.
- **Not available:** `CFMachPort`, `CFTree`,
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
- Added for the first real application (REAL_APPLICATIONS.md R3,
  `objc/fscript.nc`, `objc/fcollect.nc`, `objc/furl.nc`,
  `libraries/cf/urlkeys.nc`):
  - **Subclasses of `NSDictionary` and `NSMutableDictionary`**, the
    class-cluster subclassing Apple documents. The abstract classes'
    initializers return such an instance unchanged; the methods it
    inherits work through its primitive methods (`count`, `objectForKey:`,
    `keyEnumerator`, `setObject:forKey:`, `removeObjectForKey:`), reading
    ones over a snapshot made with `keyEnumerator` and `objectForKey:`;
    a primitive it does not override raises `NSInvalidArgumentException`
    naming it. `-copy` gives a CF dictionary. CF functions are not given
    such an object's contents (planned), nor is property-list
    serialization except of the receiver of `-writeToFile:atomically:` and
    the `-writeToURL:` methods. The other class clusters (`NSArray`,
    `NSString`, ...) are not yet subclassable this way (planned).
  - **`NSAssertionHandler`**: one per thread, in the thread dictionary
    under `NSAssertionHandlerKey`; both methods log "*** Assertion failure
    in -[Class selector], FILE:LINE" (or "FUNCTION(), FILE:LINE") as
    `NSLog` does and raise `NSInternalInconsistencyException` with the
    formatted description. The SDK's `NSAssert`, `NSCAssert`,
    `NSParameterAssert` and `NSCParameterAssert` send them.
  - **`NSAppleScript`** (REAL_APPLICATIONS.md RD-8): keeps its source,
    never compiles; `-compileAndReturnError:` answers NO and
    `-executeAndReturnError:` nil with an error dictionary
    (`NSAppleScriptErrorNumber` -1750, `NSAppleScriptErrorMessage`,
    `NSAppleScriptErrorBriefMessage`) and a warning naming NSAppleScript.
  - **Desktop services without the service** (REAL_APPLICATIONS.md RD-10,
    R4c): `NSUserNotification` and `NSUserNotificationCenter` (delivery is
    logged, kept and told to the delegate; nothing is shown on the desktop
    yet), `NSAppleEventManager` (handlers kept, never called),
    `NSURLRequest` (a URL kept; nothing loads it), and NSFileHandle's
    `readInBackgroundAndNotify` and `...ForModes:` on the run loop.
  - **AppKit additions for the same application**: the older pasteboard
    type names (`NSStringPboardType`, `NSURLPboardType`,
    `NSFilenamesPboardType`), `NSFontManager` (shared, `convertFont:toSize:`),
    `NSProgressIndicator`'s `usesThreadedAnimation` (kept; a hint),
    `NSTextStorage`'s `font` and `foregroundColor`, and `NSStatusBar`,
    whose `+systemStatusBar` stops the program with status 5.
  - **`-[NSURL getResourceValue:forKey:error:]`** for file URLs and
    `NSURLIsRegularFileKey`, `NSURLIsDirectoryKey`, `NSURLFileSizeKey`,
    `NSURLFileAllocatedSizeKey` and `NSURLTotalFileAllocatedSizeKey` (the
    item itself, by `lstat`; the allocated sizes are blocks × 512; sizes
    are nil for items that are not regular files; YES with nil for other
    keys; NO with Cocoa error 260 for a missing item, 262 for a URL that is
    not a file URL). The key strings are each constant's name.
  - **`-[NSString initWithFormat:arguments:]`**, and
    **`kCFCoreFoundationVersionNumber`**, whose value 1212.0 is Quasar's
    choice (RD-8).

## 5b. CoreServices

`libraries/coreservices.nc`, `<CoreServices/CoreServices.h>`
(REAL_APPLICATIONS.md R3):

- `LSRegisterURL(url, update)`: the file URL must name an application
  bundle whose `CFBundleExecutable` is there. Quasar keeps no system-wide
  database: the applications a process registers are its database. The
  installed applications stay the directories `quasar list` scans. Success
  is 0 (noErr); every failure is -1 with a warning, because Apple names the
  `kLS…` error codes without documenting their values.
- `LSCopyApplicationURLsForURL(url, roles)`: the registered applications
  that can open the URL, in registration order, or NULL. A file URL
  matches a `CFBundleDocumentTypes` entry listing its extension (without
  case) or `*` in `CFBundleTypeExtensions`; another URL matches a scheme in
  `CFBundleURLTypes`/`CFBundleURLSchemes`. Types given only as
  `LSItemContentTypes` are not matched (Quasar has no type database), and
  the role mask is not applied (Apple does not document its values).
- `kUTTypeItem`, `kUTTypeFolder`, `kUTTypePlainText`,
  `kUTTypeApplicationBundle` and `kUTTypeAppleICNS`, with the identifiers
  Apple's "System-Declared Uniform Type Identifiers" lists.

## 5c. Security (Authorization Services)

`libraries/security.nc`, `<Security/Security.h>`,
`<Security/Authorization.h>` (REAL_APPLICATIONS.md RD-9, R4b). Quasar has
no Security Server: it makes references and grants no right.

- `AuthorizationCreate(rights, environment, flags, authorization)`: a
  reference in `*authorization` (nothing when it is NULL); a rights set
  with items fails with a warning naming the first right, and
  `*authorization` is NULL.
- `AuthorizationCopyRights(authorization, rights, environment, flags,
  authorizedRights)`: an empty set succeeds; any right fails with a
  warning naming it; `*authorizedRights` (when asked for) is NULL; a
  reference that is not one, or was freed, fails.
- `AuthorizationFree(authorization, flags)`: frees a reference; freeing
  one twice, or something that is not one, fails with a warning.
- Success is `errAuthorizationSuccess` (0); every failure is -1, as Apple
  names the other codes without giving their values. Flags and
  environments are accepted and not used; the SDK declares no flag
  values, which Apple does not document.

## 5d. WebKit (WebView for nibs)

`cocoa/webkit.nc`, not declared in the SDK (REAL_APPLICATIONS.md RD-5,
R4b). `WebView` is an `NSView` subclass that decodes from nibs
(`Preferences`, `GroupName`, `FrameName`, `UseBackForwardList`,
`AllowsUndo`, `NSDragTypes`, besides NSView's keys) and keeps its
preferences, names, flags and six delegates;
`-initWithFrame:frameName:groupName:` makes one in code. `mainFrame`,
`mainFrameURL`, `setMainFrameURL:`, `makeTextLarger:`, `makeTextSmaller:`
and `stringByEvaluatingJavaScriptFromString:` stop the program with the
message's name (status 5): Quasar renders no web content.
`WebPreferences` decodes `Identifier` and `Values` and keeps them, never
applied.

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

## 6b. CoreText

Fonts, lines, glyph runs, paragraph styles and frames (93 symbols, APPKIT.md
A3) over Pango, HarfBuzz and fontconfig: `quasar` opens
libpangocairo-1.0.so.0 with `dlopen` when the first font is made
(`QUASAR_PANGO_LIBRARY` names another file; Pango 1.44 or later). These
are Debian libraries outside Quasar's own code (APPKIT.md AD-2's rule).
Without Pango every function that needs a font returns NULL with a
warning naming the package, `quasar doctor` warns, and paragraph styles
still work. Text is laid out without hinting and with unrounded glyph
positions, so it scales smoothly; one lock serialises Quasar's use of
Pango.

**Fonts** (`CTFont.h`, `CTFontDescriptor.h`, `CTFontManager.h`). Names
are mapped by AD-6's table: Apple's sans-serif names (the system UI font,
Helvetica, Helvetica Neue, Arial, Lucida Grande, Geneva, Verdana, Tahoma,
SF Pro) to fontconfig's `sans-serif`, the serif ones (Times, Times New
Roman, Georgia, Palatino, Baskerville, New York) to `serif`, the
monospaced ones (Menlo, Monaco, Courier, Courier New, SF Mono, Andale
Mono) to `monospace`; a PostScript or space-separated style suffix
(`-Bold`, ` Italic`, `-BoldOblique`, `Light`, `Medium`, `Semibold`,
`Heavy`, ...) sets the weight and slant. Any other name is given to
fontconfig as a family, so a host family works by name; a name fontconfig
does not know falls back to its default (sans-serif) — as CoreText
falls back — while `NSFont`'s `fontWithName:size:` is nil (§7a). Size 0
is 12. Fonts report the host font's own names (`CopyPostScriptName`,
`FamilyName`, `FullName`, `DisplayName`). Bold and italic are always
available: Pango synthesizes them when the family has no such face.
- `CTFontCreateUIFontForLanguage`: sans-serif (monospace for
  `kCTFontUIFontUserFixedPitch`), bold for the emphasized types, at
  AppKit's sizes (system 13, small 11, mini 9, label 10, tool tips 11,
  user and application 12, fixed pitch 10); NULL for
  `kCTFontUIFontNone`.
- Metrics from the font (HarfBuzz): ascent, descent, leading, units per
  em, cap and x height (the OS/2 table, or HarfBuzz's estimate when the
  table has none), underline position and thickness (the post table),
  slant (0, or -12 degrees for an italic). Symbolic traits: bold,
  italic, monospace, and a class (sans-serif or serif).
- Glyphs: `GetGlyphsForCharacters` (surrogate pairs take two entries, the
  glyph in the first), `GetAdvancesForGlyphs` (horizontal), and
  `GetBoundingRectsForGlyphs` (ink boxes, y up).
- Copies with another size, family, attributes, or symbolic traits
  (bold and italic; others ignored).
- Descriptors hold an attribute dictionary (name, family, size, traits
  with the symbolic trait and the weight, style name); a font is made
  from the family (or name), size, and bold and italic traits.
  `CTFontCopyFontDescriptor`, `CTFontCopyAttribute`.
- `CTFontManagerCopyAvailableFontFamilyNames`: fontconfig's families,
  sorted.
- Matrices are kept and returned but do not transform the glyphs; text is
  transformed by the context's text matrix and CTM.

**Lines and runs** (`CTLine.h`, `CTRun.h`, `CTStringAttributes.h`). A
line is an attributed string laid out by Pango as one line: shaped by
HarfBuzz and ordered by Pango's bidirectional algorithm (fribidi), so
right-to-left scripts, joining (Arabic), ligatures and combining marks
come out as the font shapes them. Newlines take no space and draw
nothing. Attributes drawn: `kCTFontAttributeName` (Helvetica 12 when
missing), `kCTForegroundColorAttributeName` (a `CGColor`; AppKit's
`NSForegroundColorAttributeName` too; black when missing),
`kCTForegroundColorFromContextAttributeName` (the context's fill
colour), `kCTKernAttributeName` (between characters, as Pango's letter
spacing: CoreText also adds it after the last), `kCTUnderlineStyleAttributeName`
(single; thick drawn single; double) and AppKit's
`NSStrikethroughStyleAttributeName`; other attributes are kept in the
runs' dictionaries.
- Typographic bounds (ascent and descent of the line's fonts, the
  largest leading, the width), image bounds (the ink, y up; the context
  is not used), trailing white space width, the string range, the
  string index nearest an x position, the x offset of an index, the pen
  offset for a flush factor.
- Glyph runs: one per stretch of one font and one attribute dictionary,
  in visual order. A run's glyphs, positions (from the line's origin, y
  up), advances, string indices (UTF-16, as `CFString`'s), attributes,
  status (right to left; non-monotonic) and typographic bounds; a
  right-to-left run keeps its glyphs in logical order (string indices
  increase, positions decrease).
- `CTLineDraw` draws at the context's text position along its text
  matrix (`CGContextSetTextPosition`, `CGContextSetTextMatrix`; the text
  matrix and position are not part of the graphics state, as in
  CoreGraphics), with the CTM, clip, global alpha, blend mode and shadow;
  the text position is not moved. Only bitmap contexts draw text (a
  NULL or other context is warned about). `CGContextSetTextDrawingMode`
  accepts `kCGTextFill` only; the other modes are refused with a
  warning.
- Not provided: `CTLineCreateTruncatedLine`, `CTLineCreateJustifiedLine`,
  `CTTypesetter`, `CTRunDraw`, `CTFontDrawGlyphs`, `CGContextShowGlyphs`
  and the other `CGFont` and glyph-drawing functions, vertical text,
  ruby, tab stops.

**Paragraph styles** (`CTParagraphStyle.h`): created from settings (a
setting whose value size is not the specifier's is ignored with a
warning), copied, read with `GetValueForSpecifier`. Every specifier's
value is kept; frames apply the alignment, line break mode, line height
multiple, minimum and maximum line height, line spacing (adjustment and
the deprecated one), spacing after and before paragraphs, and the three
indents (a positive tail indent counts from the leading edge, a negative
or zero one from the trailing edge). Tab stops, the writing direction
and line bounds options are not used.

**Framesetters and frames** (`CTFramesetter.h`, `CTFrame.h`). A frame
sets a range of the string (length 0: to the end) in a path's bounding
box (a non-rectangular path sets text in its box), from the top:
- Each paragraph (ended by LF, CR, CR LF or U+2029) is laid out with the
  paragraph style at its first character: wrapped at words (a word
  longer than the line breaks between characters) or, for
  `kCTLineBreakByCharWrapping`, at characters; not wrapped for the
  clipping and truncating modes (text past the width is drawn; Quasar
  does not truncate).
- A space followed by a combining mark is set as a no-break space, as
  Unicode draws such a mark, so a line does not break between the two
  (UAX #14 allows a break there). Pango 1.56 aborts the process when it
  wraps that pair at a width of about 2 points or less; the random-text
  test in `text` found it, and 12,000 random layouts against Pango
  directly crashed only on that pair (none after the substitution).
- A line's height is its ascent + descent + leading, times the line
  height multiple, within the minimum and maximum; then the line
  spacing; paragraphs add their spacing after and (except the first)
  before.
- A line that does not fit wholly in the height is left out, with every
  line after it; the visible range ends before it.
- Alignment per line: natural is right for a right-to-left line;
  justified lines are spread by Pango, a paragraph's last line is not.
- Line origins are from the box's origin, y up; `CTFrameDraw` draws
  each line at the box's origin plus its own, and restores the text
  position.
- `CTFramesetterSuggestFrameSizeWithConstraints`: the size the lines
  take (the widest line without its trailing white space; the top to the
  last line's bottom) and the range that fits; a constraint of 1e7 or
  more is unlimited. The frame attributes are kept and returned but not
  used.

## 7. AppKit

`NSBeep`, which writes BEL to standard error when that is a terminal;
the text classes and string drawing of APPKIT.md A3 (§7a); the drawing
classes of A4 (§7b); and A4's application core, offscreen (§7c):
`NSApplication`, `NSResponder`, `NSView`, `NSWindow`, `NSEvent`,
`NSTrackingArea`, `NSScreen`, `NSCursor`; and A5's window system
(§7d): windows on the desktop through GTK 4, input, cursors, full
screen, `NSPasteboard` over the desktop's clipboard, the appearance from
the session; and A6's controls and menus (§7e); A7–A9's containers,
text, panels, documents and nibs (§7f–§7i, NIBS.md); and A11a–A11c's
Cocoa bindings with `NSUserDefaultsController`, `NSObjectController`,
`NSArrayController` and the tables' bindings (§7j). The rest is planned
in APPKIT.md. Programs that import any other AppKit
symbol are refused with the list of missing symbols.

## 7a. AppKit's text

- **`NSFont`** is the class of CoreText's `CTFont` objects (toll-free
  bridged): the system, bold system, weighted (above
  `NSFontWeightMedium` is bold), monospaced, user, fixed-pitch, label,
  message, menu, tool tips, title bar and control content fonts; the
  three standard sizes (13, 11, 10); `fontWithName:size:` (nil for a
  name that is neither one of Apple's, nor a generic family, nor a host
  font) and `fontWithDescriptor:size:`; the name, family, display name,
  metrics (`descender` negative), italic angle, `isFixedPitch` and
  descriptor. Fonts are immutable: `copy` returns the font.
- **`NSFontDescriptor`** is `CTFontDescriptor`'s class: made from a name
  and size or attributes; its attributes, an attribute by key, the
  PostScript name, size and symbolic traits; copies with traits (which
  replace the descriptor's), a family, or added attributes. The
  attribute keys (`NSFontNameAttribute`, ...) and the `NSFontWeight`
  constants are exported.
- **`NSParagraphStyle`** and **`NSMutableParagraphStyle`** are
  `CTParagraphStyle` objects, whose class is `NSMutableParagraphStyle`
  (a subclass of `NSParagraphStyle`): `defaultParagraphStyle`,
  `alloc`/`init` (mutable from `NSMutableParagraphStyle`), `copy`
  (immutable) and `mutableCopy`, every property (alignment, line break
  mode, writing direction, the spacings, indents, line heights and
  multiple, default tab interval, hyphenation factor, tab stops, empty).
  The setters raise `NSInvalidArgumentException` on an immutable style.
  Hyphenation is not kept.
- **`NSGraphicsContext`**, so far: `graphicsContextWithCGContext:flipped:`
  (bitmap contexts only; nil with a warning for others), the current
  context (one per process until A4 makes it per thread),
  `saveGraphicsState` and `restoreGraphicsState` (class: the current
  context and its graphics state; instance: the graphics state),
  `CGContext`, `graphicsPort`, `isFlipped`.
- **String drawing** (`NSStringDrawing.h`): `NSString`'s
  `sizeWithAttributes:`, `drawAtPoint:withAttributes:`,
  `drawInRect:withAttributes:`, `boundingRectWithSize:options:attributes:`
  (with or without a context, which is ignored), and `NSAttributedString`'s
  `size`, `drawAtPoint:`, `drawInRect:`, `boundingRectWithSize:options:`
  (and `context:`). Text is set as frames set it (§6b), into the current
  context's `CGContext`: at a point without wrapping (the point is the
  text's bottom left, or top left in a flipped context, where the text is
  drawn upright), or in a rectangle wrapped at its width and clipped to
  it. Missing attributes are Helvetica 12 and black. Sizes are the widest
  line without its trailing white space by the lines' heights. With
  `NSStringDrawingUsesLineFragmentOrigin` the bounding rectangle is the
  wrapped lines' from (0, 0); without it, the text as one line from its
  baseline (y is minus the descent); the other options are ignored.
  Without a current context drawing warns and does nothing.
- The attribute keys `NSFontAttributeName`,
  `NSForegroundColorAttributeName`, `NSParagraphStyleAttributeName`,
  `NSKernAttributeName`, `NSUnderlineStyleAttributeName`,
  `NSStrikethroughStyleAttributeName` (all drawn) and
  `NSBackgroundColorAttributeName`, `NSBaselineOffsetAttributeName`,
  `NSLigatureAttributeName` (kept, not drawn) are exported; they are the
  same strings as CoreText's keys where CoreText has one. Until `NSColor`
  (A4) the foreground colour is a `CGColor`; since A4 it may also be an
  `NSColor`.

## 7b. AppKit's drawing classes

- **`NSColor`** (`cocoa/nscolor.nc`): RGB (sRGB, calibrated and device
  RGB are not told apart: there is no colour management, §6) and gray
  colours with alpha, made from components or HSB; the component accessors (`redComponent`, ...) raise
  `NSInvalidArgumentException` for a colour of another kind, as AppKit
  documents, and `colorUsingColorSpace:` converts; `blendedColorWithFraction:ofColor:`,
  `colorWithAlphaComponent:`, `set`, `setFill`, `setStroke`, `CGColor`.
  The system colours (`labelColor`, `windowBackgroundColor`,
  `controlAccentColor`, ...) are resolved when used, against the current
  drawing appearance. **Quasar's choice:** their values are QuasarOS's
  palette (DESKTOP.md DD-6), not macOS's. `colorNamed:` finds nothing
  (no asset catalogs).
- **`NSAppearance`**: `NSAppearanceNameAqua` and
  `NSAppearanceNameDarkAqua` (light and dark); `appearanceNamed:`,
  `currentDrawingAppearance`, `bestMatchFromAppearancesWithNames:`. The
  application's appearance is light unless `QUASAR_APPEARANCE=dark`
  (A5 will follow the session's theme).
- **`NSColorSpace`**: the sRGB, generic RGB, device RGB and gray spaces
  and their `CGColorSpace`.
- **`NSBezierPath`** (`cocoa/bezier.nc`) over a `CGMutablePath`, with its
  own line width, cap, join, miter limit, flatness, dash and winding rule;
  rectangles, ovals, rounded rectangles, arcs, lines, curves, `stroke`,
  `fill`, `addClip`, `setClip`, `containsPoint:`, bounds, elements (move
  0, line 1, cubic curve 2, close 3, quadratic 4), `transformUsingAffineTransform:`.
  A line or curve with no current point raises `NSGenericException`.
  `NSRectFill`, `NSFrameRect`, `NSRectClip` and their variants draw with
  the current fill colour and `NSCompositingOperationCopy`; without a
  current context they warn and do nothing.
- **`NSImage`**, **`NSImageRep`**, **`NSBitmapImageRep`**
  (`cocoa/nsimage.nc`): a bitmap representation is an RGBA bitmap
  context, from a `CGImage`, PNG or JPEG data, or empty; pixels by
  `colorAtX:y:`/`setColor:atX:y:` and `bitmapData`; PNG and JPEG out
  with `representationUsingType:properties:`. Images: from files, data,
  bundles (`imageNamed:` looks for the name, `.png`, `.jpg`, `.jpeg` in
  the main bundle), `lockFocus`/`unlockFocus`,
  `imageWithSize:flipped:drawingHandler:`, drawing at a point or in a
  rectangle with an operation and fraction, `CGImageForProposedRect:context:hints:`.
  Not done: TIFF, PDF and EPS representations, several representations
  per image, template tinting, cap insets.
- **`NSGraphicsContext`** (completed from §7a): per thread; from a
  window (`-[NSWindow graphicsContext]`) or a bitmap image rep; `currentContextDrawingToScreen` (NO
  offscreen), the compositing operation, image interpolation,
  `flushGraphics`.
- **`NSAffineTransform`** (Foundation, `objc/faffine.nc`): the matrix is
  CGAffineTransform's; translate, rotate and scale apply before the
  transform, `appendTransform:` after, `prependTransform:` before;
  `invert` leaves a singular matrix unchanged (CGAffineTransformInvert's
  rule); `set`, `concat` and `transformBezierPath:` are AppKit's.
- **Foundation's geometry functions** (`objc/fgeometry.nc`): a rectangle
  with a width or height of 0 or less is empty; the intersection of
  rectangles that do not meet is `NSZeroRect`; the union ignores empty
  rectangles; `NSPointInRect` takes the minimum edges in and the maximum
  out; `NSMouseInRect` unflipped takes the maximum y in and the minimum y
  out; `NSStringFromRect`/`NSRectFromString` and the others.

## 7c. AppKit's application core (offscreen)

Windows are offscreen (APPKIT.md AD-10) until A5 shows them: each
window draws into a bitmap context the size of its content area, one
pixel a point.

- **`NSResponder`** (`cocoa/view.nc`): the next responder and the
  24 event messages, each passed on to the next responder; at the end of
  the chain a key down beeps (`noResponderFor:`), the rest are dropped.
  `tryToPerform:with:`, `acceptsFirstResponder` (NO),
  `becomeFirstResponder`/`resignFirstResponder` (YES).
- **`NSView`**: frame and bounds (origin, size, rotation), flipped views,
  the hierarchy (`addSubview:`, `addSubview:positioned:relativeTo:`,
  `removeFromSuperview`, `replaceSubview:with:`, the will/did hooks;
  adding an ancestor raises `NSInvalidArgumentException`), conversion
  of points, sizes and rectangles between views and the window (a
  rectangle converts to the bounding box of its corners), autoresizing
  (the change along an axis shared evenly by the flexible parts),
  `setNeedsDisplay:`/`setNeedsDisplayInRect:` (a dirty region kept by
  the window, in its coordinates), `displayIfNeeded`, `display`,
  `drawRect:` called back to front for the views meeting the dirty
  region, clipped to the view and its ancestors, with a current context
  whose `isFlipped` is the view's; `alphaValue` below 1 draws the view in
  a transparency layer; `lockFocus`; `cacheDisplayInRect:toBitmapImageRep:`;
  `hitTest:` (frontmost first; hidden views are not hit), tags,
  `viewWithTag:`, `isDescendantOf:`, `ancestorSharedWithView:`,
  `visibleRect`, `wantsLayer` (kept). **Quasar's choices:** bounds
  rotation keeps the bounds rectangle as set (macOS reports the rotated
  bounding box); views always clip to their bounds.
- **`NSWindow`** (`cocoa/window.nc`): `initWithContentRect:styleMask:backing:defer:`
  (and with a screen), frame and content rectangles (a 28-point title bar
  unless borderless or full-size content; the bar is not drawn), the
  content view (made and sized), title, style mask, level, ordering
  (`orderFront:`, `orderOut:`, `orderBack:`, `makeKeyAndOrderFront:`;
  the list is kept front to back by level), key and main windows (with
  their notifications, to the delegate and then the default center), a
  window that is ordered out handing them to the next, `close`,
  `performClose:` (`windowShouldClose:`), `miniaturize:` (ordered out),
  `zoom:` (toggles with the visible frame), `center`, minimum and maximum
  sizes, `setFrame:display:` (resizes the backing and the content view,
  posts DidResize and DidMove), the first responder, the background
  colour, `display`, `displayIfNeeded`, `graphicsContext`,
  `windowNumber`, `windowNumbersWithOptions:`,
  `windowNumberAtPoint:belowWindowWithWindowNumber:`, `convertRectToScreen:`
  and back. The delegate is a zeroing weak reference. **Quasar's
  choice:** `close` does not release the window (the window list's
  reference is the one dropped), whatever `releasedWhenClosed` says, so
  an ARC program's references stay right.
- **`NSScreen`**: one screen, `QUASAR_SCREEN=WxH` points (1440x900 when
  unset or invalid), scale 1; the visible frame is the frame less a
  24-point menu bar.
- **`NSCursor`**: the system cursors (arrow, I-beam, crosshair, pointing
  hand, resize, ...), `set`, `push`/`pop`, `hide`/`unhide`, the current
  cursor. Offscreen, nothing is drawn: the current cursor is state that
  tests read.
- **`NSEvent`** (`cocoa/event.nc`): mouse, key, scroll, flags-changed and
  application-defined events from their constructors (a wrong type
  raises `NSInvalidArgumentException`), their accessors (`characters`,
  `keyCode` and the other key accessors raise
  `NSInternalInconsistencyException` for other events), the modifier
  flags, `locationInWindow`, `clickCount`, `buttonNumber`, the scrolling
  deltas, `description`; `addLocalMonitorForEventsMatchingMask:handler:`
  (the handler may replace or swallow the event) and
  `removeMonitor:`; global monitors return nil (no other applications
  offscreen).
- **`NSTrackingArea`**: owners get `mouseEntered:`, `mouseExited:`,
  `mouseMoved:` and `cursorUpdate:` by the area's options (active
  always, in the key window, in the active application, or when first
  responder; in the visible rect; enabled during drags). An area without
  an Active option raises. Views' cursor rectangles
  (`addCursorRect:cursor:`, `resetCursorRects`) set the cursor.
- **`-[NSWindow sendEvent:]`**: a mouse down goes to the view `hitTest:`
  finds, a left down first making the window key and then reaching the
  view only if it `acceptsFirstMouse:`; the view becomes first responder
  if it accepts; drags and the up go to the view that got the down; keys
  go to the first responder, a key down with Command first to
  `performKeyEquivalent:` down the view hierarchy; scroll wheel to the
  view under the mouse; mouse moved to the first responder when the
  window accepts mouse-moved events.
- **`NSApplication`** (`cocoa/application.nc`): `sharedApplication`,
  `NSApp`, the delegate (zeroing weak), `finishLaunching` (Will/Did
  FinishLaunching, Will/DidBecomeActive: Quasar's order), `run`,
  `stop:` (checked after an event, as on macOS), `isRunning`,
  `terminate:` (`applicationShouldTerminate:` Now, Cancel, or Later until
  `replyToApplicationShouldTerminate:`; then WillTerminate and exit status
  0), `applicationShouldTerminateAfterLastWindowClosed:`, the event queue
  (`postEvent:atStart:` from any thread, `nextEventMatchingMask:untilDate:inMode:dequeue:`
  on the main thread only, else `NSInternalInconsistencyException`,
  `discardEventsMatchingMask:beforeEvent:`, `currentEvent`),
  `sendEvent:`, `sendAction:to:from:` and `targetForAction:` along the
  responder chain, windows, key and main windows, `activateIgnoringOtherApps:`,
  `hide:`/`unhide:`, the appearance. `NSEventTrackingRunLoopMode` and
  `NSModalPanelRunLoopMode` are common modes. `NSWindow`'s
  `nextEventMatchingMask:` runs in the tracking mode.
- **`NSApplicationMain`**: `NSPrincipalClass` from the main bundle's
  `Info.plist` (`NSApplication` when missing; an unknown class gives
  status 5), then `run`. `NSMainNibFile` is loaded with the
  application as File's Owner before `run` (APPKIT.md A9d, NIBS.md §15);
  a missing or refused main nib, or `NSMainStoryboardFile`, gives status 5.
- **The offscreen script** (AD-10): with `QUASAR_APPKIT_SCRIPT=FILE`, the
  application is driven by a file of commands, one a line, taken only
  when the program waits for an event and none is queued, so runs are
  deterministic: `click`, `doubleclick`, `tripleclick`, `rightclick`, `down`, `drag`,
  `up`, `move`, `scroll`, `key SPEC` (modifiers `cmd`, `shift`, `ctrl`,
  `alt`, `fn` with `+`; named keys such as `return`, `tab`, `left`,
  `f5`; US-keyboard key codes, Shift for capitals and shifted symbols),
  `type TEXT` (UTF-8), `resize W H` (as a user does), `snapshot NAME`
  (the window as PNG in `QUASAR_SNAPSHOT_DIR`), `windows` (each window
  on screen, front to back, as `quasar: window: TITLE (W x H)` with its
  content size on standard error; since REAL_APPLICATIONS.md R4d),
  `wait SECONDS`, `quit`;
  `#` comments. Points are in the key window's content coordinates. An
  invalid line stops the program with status 2 and the line's number; at
  the end of the script the application is sent `terminate:`, and if it
  does not terminate Quasar warns and exits with status 0.
  `snapcmp` (`tests/appkit/snapcmp.nc`) compares a snapshot with an
  expected PNG, with a per-channel tolerance and a number of pixels
  allowed to differ.

## 7d. AppKit on the desktop (the window system)

APPKIT.md A5; `cocoa/gtkwin.nc` and `cocoa/pasteboard.nc`.

- **The backend.** When `NSApplication` starts, GTK 4 (4.8 or later) is
  opened with `dlopen` (`libgtk-4.so.1`; `QUASAR_GTK_LIBRARY` names
  another file) and connected to the display (AD-3, AD-4). The offscreen
  backend (§7c) is used instead when `QUASAR_APPKIT_SCRIPT` is set or
  `QUASAR_APPKIT_BACKEND=offscreen`; another value of
  `QUASAR_APPKIT_BACKEND` warns and uses GTK. Without GTK, or without a
  display, the program stops with status 5 and an error naming
  `QUASAR_APPKIT_BACKEND=offscreen`. The application ID (Wayland's
  app_id) is the one QuasarOS gives a macOS application's windows
  (DESKTOP.md DD-11, DD-12): `quasar.` and the bundle identifier, else
  `quasar.app-` and the program's file name, with bytes outside
  `[A-Za-z0-9._-]` replaced by `_`, so the dock matches the windows to
  the application's entry.
- **The event loop** (AD-5): GLib's main context is polled by the main
  run loop with its own descriptors, in every mode, so timers, sources,
  dispatch's main queue and GTK's events share one wait. GTK's callbacks
  only queue; the work (resizes, close requests, activation) is done by a
  run loop source, and events go to `NSApp`'s queue as `NSEvent`s.
- **Windows** (AD-7): each `NSWindow` ordered in becomes a `GtkWindow`
  holding a drawing area that paints the window's backing store; the
  compositor draws the title bar (server-side decorations under labwc,
  GTK's own otherwise). Title, content size, minimum and maximum sizes,
  ordering out (hidden), `miniaturize:` (minimized; the window still
  counts as open for `applicationShouldTerminateAfterLastWindowClosed:`),
  `toggleFullScreen:` (the screen's frame, with the four
  `NSWindow...FullScreen` notifications and `windowWill/DidEnter/ExitFullScreen:`;
  leaving restores the frame), and closing. A resize by the compositor
  keeps the frame's top left and posts `NSWindowDidResizeNotification`;
  the close button sends `performClose:` (`windowShouldClose:` can
  refuse). The window frame's origin is AppKit's, not the compositor's:
  Wayland does not tell clients where their windows are.
- **The screen**: the first monitor's size in points (scale 1).
  `backingScaleFactor` is 1 and drawing is not scaled for high-density
  monitors (planned).
- **Input**: pointer moves, drags and leaving the window (a move far
  outside, for tracking areas); buttons (GTK's 1 is the left, 3 the
  right with `buttonNumber` 1, 2 the middle with 2), click counts from
  GTK; scrolling (wheel steps as lines, touchpad deltas as points with
  `hasPreciseScrollingDeltas`; up and left positive). Keys: `keyCode` is
  the macOS virtual key code of the key's position (evdev codes mapped to
  `kVK_` values; 0xFFFF for keys without one); characters from the input
  method (dead keys, compose, IMEs: a dead key is a key down with empty
  `characters`) or from the key's symbol (arrows, function keys and the
  editing keys as AppKit's function-key characters, with the Function
  flag, and NumericPad for arrows); `isARepeat` for a held key; modifier
  keys post `NSEventTypeFlagsChanged`. Modifiers (AD-9, owner decision
  AO-1 pending; Quasar follows the recommendation): Ctrl reports Command
  and Alt Option by default, so Control cannot be typed;
  `QUASAR_COMMAND_KEY=super` makes Super Command and Ctrl Control.
- **Cursors**: `NSCursor`'s cursors by their CSS names (`default`,
  `text`, `crosshair`, `pointer`, the resize names), set on every window;
  `hide` uses `none`.
- **`NSPasteboard`**: pasteboards by name (`generalPasteboard`,
  `pasteboardWithName:`, `pasteboardWithUniqueName`), `changeCount`,
  `clearContents`, `declareTypes:owner:`, `addTypes:owner:`,
  `setData:`/`setString:forType:`, `dataForType:`, `stringForType:`,
  `types`, `availableTypeFromArray:`, `writeObjects:` and
  `readObjectsForClasses:options:`/`canReadObjectForClasses:options:`
  (strings and URLs), the type and name constants. The general
  pasteboard is the desktop's clipboard when GTK is connected: strings
  are offered as `text/plain;charset=utf-8`, `text/plain` and
  `UTF8_STRING`, PNG, TIFF, RTF and HTML by their MIME types, URLs as
  `text/uri-list`; reading another program's clipboard waits for its
  answer (at most two seconds). Other pasteboards, and the general one
  offscreen, live in the process. Not done: `NSPasteboardItem`, property
  lists, promised data, the find and drag pasteboards' sharing.
- **The appearance** (DESKTOP.md DD-6): when `QUASAR_APPEARANCE` is
  unset, the session's choice is read from the link
  `$XDG_STATE_HOME/quasaros/xdg` (default `~/.local/state`): a target
  named `dark` gives `NSAppearanceNameDarkAqua`, `light` Aqua; without
  the link (not a QuasarOS session) it stays light.
- Not done: scale factors above 1, more than one screen, window
  positions, window levels and ordering between windows on the desktop
  (the compositor decides), drag and drop (A8).

## 7e. AppKit's controls and menus

APPKIT.md A6; `cocoa/control.nc`, `cocoa/fields.nc` and `cocoa/menu.nc`.
All of them are drawn in QuasarOS's look (DESKTOP.md DD-6), not Aqua,
in the view's effective appearance (light or dark): rounded bezels in
the palette's control and border colours, the accent colour for
default buttons, selections and progress, and a focus ring in
`keyboardFocusIndicatorColor` round the key window's first responder.

- **Cells and controls.** `NSCell`, `NSActionCell`, `NSControl`: a
  control keeps its value, state and settings in its cell (`+cellClass`
  makes the one `initWithFrame:` creates); `objectValue`,
  `stringValue`, `intValue`, `integerValue`, `doubleValue`,
  `floatValue`, `enabled`, `font`, `alignment`, `continuous` are the
  cell's. An `NSActionCell` keeps the target, action and tag (a plain
  `NSCell`'s tag is -1). `sendAction:to:` goes through `NSApp`'s
  `sendAction:to:from:` (a nil target: the responder chain), or
  straight to the target without an `NSApplication`. Cells do not draw
  (`drawWithFrame:inView:` is not provided): controls draw themselves.
- **The key view loop.** `nextKeyView`, `previousKeyView`,
  `nextValidKeyView`, `canBecomeKeyView`, `focusRingType`; the window's
  `selectNextKeyView:`, `selectPreviousKeyView:`,
  `selectKeyViewFollowingView:`, `selectKeyViewPrecedingView:`, and Tab
  and Shift-Tab in a window. Buttons and other controls that are not
  edited join the loop but are not made first responder by a click
  (macOS without full keyboard access); `refusesFirstResponder` keeps
  them out.
- **`NSButton`, `NSButtonCell`**: the button types as documented
  (momentary, push on/push off, toggle, switch (check box, with
  `allowsMixedState` mixed), radio (turning off the radio buttons with
  the same superview and action)); title, image and image position;
  `performClick:` and the space bar; `keyEquivalent` with
  `keyEquivalentModifierMask` (Return for a default button, Escape for
  a cancel button); `+buttonWithTitle:target:action:` and the other
  factories. `NSBox` (primary, separator, custom), `NSImageView`
  (scaling and alignment), `NSProgressIndicator` (bar, determinate or
  not, and spinning; `startAnimation:` sets `isAnimating` but no
  animation frames are drawn).
- **`NSTextField`, `NSSecureTextField`** with their cells: labels
  (`labelWithString:`) and editable fields (`textFieldWithString:`),
  placeholder strings. An editable or selectable field is edited by its
  own field editor once it is first responder (a click or Tab): typing,
  deleting, the arrows with and without Shift, Home and End, Command-A,
  -C, -X, -V with the general pasteboard (and `selectAll:`, `copy:`,
  `cut:`, `paste:`, `delete:` through the responder chain), clicks and
  drags selecting, double clicks a word, triple clicks everything.
  Return ends the editing and sends the action; Tab and Shift-Tab end it
  and move along the key view loop; Option-Tab inserts a tab (the
  standard `insertTabIgnoringFieldEditor:` binding). The delegate's
  `control:textShouldBeginEditing:` and `control:textShouldEndEditing:`
  are asked, and `controlTextDidBeginEditing:`, `controlTextDidChange:`
  and `controlTextDidEndEditing:` sent (with `NSTextMovementUserInfoKey`)
  and posted. A secure field draws bullets and does not copy. One line;
  no `NSText` object (`currentEditor` and `fieldEditor:forObject:` are
  not provided), no undo in the field, no preedit drawn.
- **Formatters** (APPKIT.md A13b; `cocoa/control.nc`, `cocoa/fields.nc`):
  `NSCell`'s and `NSControl`'s `formatter` (an `NSFormatter`, retained;
  another object: `NSInvalidArgumentException`). The value is shown
  through `stringForObjectValue:`, and the field editor starts with
  `editingStringForObjectValue:` where the formatter has it; a formatter
  answering nil shows a string value as it is and other values as the
  empty string (Quasar's choice). `setStringValue:`, and setting a
  formatter on a cell whose value is a string, convert the string with
  `getObjectValue:forString:errorDescription:`, keeping the string when
  it cannot be converted. When the editing ends (Return, Tab, the field
  resigning) the text is converted; on failure the delegate's
  `control:didFailToFormatString:errorDescription:` decides: YES makes the
  string the value, NO keeps the field edited with its old value (no
  action, focus kept); with no such method the editing goes on too
  (Quasar's choice). `validateEditing` and values read while editing take
  only a successful conversion and do not ask the delegate (Quasar's
  choice). Foundation's number formatter has en_US_POSIX's data whatever
  the locale (FD-6), so the decimal style has no grouping.
- Not done (planned): `isPartialStringValid:...` while typing, attributed
  strings from formatters (`attributedStringForObjectValue:...`), the
  error sheet `NSControl` shows in some cases.
- **`NSSlider`** (horizontal or vertical, tick marks,
  `allowsTickMarkValuesOnly`, continuous, the arrow keys),
  **`NSStepper`** (increment, wrapping, the arrow keys),
  **`NSSegmentedControl`** (labels, images, widths, tags, enabled
  segments; select one, select any, momentary; the arrows and space).
  (A13c) Their state is their cell's: **`NSSliderCell`**,
  **`NSStepperCell`** and **`NSSegmentedCell`** (`cocoa/cells.nc`), each
  an `NSActionCell` subclass (+cellClass of the controls). The controls'
  accessors are the cell's, sent by message, and their tracking, keys and
  drawing ask the cell by message, so a program's subclass of a cell
  (set with `setCell:`, made by a control subclass's +cellClass, or
  decoded from a nib) has its overrides of the state methods reached. A
  slider or stepper cell keeps its value within its minimum and maximum
  (every value setter comes to `setObjectValue:`, which clamps; a string
  or other object gives its `doubleValue`); a copied segmented cell has
  its own segments; a cell shared by two controls is one object whose
  control view is the last control that took it (Apple's documentation
  does not describe sharing). What a control keeps itself is its
  tracking (the slider dragged, the stepper's half pressed, the segment
  pressed and the one with the keyboard focus). Not done (planned): the
  cells' drawing methods (`drawWithFrame:inView:`, `drawKnob:` and the
  rest; the controls draw), so a subclass overriding drawing is not
  reached; `NSSliderCell`'s `knobThickness`, `sliderType` (circular
  sliders) and track rectangles; `NSSegmentedCell`'s menus, tool tips
  and `interiorBackgroundStyle`.
- **`NSMenu`, `NSMenuItem`**: items with title, action, target, tag, key
  equivalent and modifier mask (Command by default; a capital letter
  implies Shift), state (on, off, mixed: a check or a dash), image,
  submenu, enabled, hidden, represented object; separators. An item is
  in at most one menu (`NSInternalInconsistencyException` otherwise); a
  bad index raises `NSRangeException`. Validation with
  `autoenablesItems` (the default): an item is enabled when it has a
  submenu, or its action's target (its own, or the responder chain's
  through `targetForAction:to:from:`) answers the action and its
  `validateMenuItem:` (else `validateUserInterfaceItem:`) says YES. The
  delegate gets `menuNeedsUpdate:`, `menuWillOpen:` and `menuDidClose:`.
  Choosing an item sends its action through `sendAction:to:from:`.
- **Key equivalents**: a key with Command or Control goes to the key
  window's `performKeyEquivalent:`, then to the main menu's
  (`performKeyEquivalent:` searches submenus; a disabled or hidden item
  does not take the key, which goes on to the first responder). Keys
  without those modifiers that no responder took are offered to the
  main menu last.
- **Showing menus.** Menus are drawn over their window's content (a
  menu stays inside its window, moved to fit), since Wayland does not
  let a program place windows. `popUpMenuPositioningItem:atLocation:inView:`,
  `popUpContextMenu:withEvent:forView:`, the menu bar and pop-up buttons
  track the pointer and keys until an item is chosen or the menu
  dismissed: hovering highlights enabled items and opens submenus;
  releasing over an item after a drag, or clicking one, chooses it (the
  release of the opening click does not); a click elsewhere or Escape
  dismisses; the arrows move, open and close submenus and step through
  the menu bar; Return or space choose.
- **The menu bar** (APPKIT.md AD-8 (a)): while `NSApp` has a
  `mainMenu`, each titled window shows the main menu's item titles in a
  bar above its content view; the frame grows by the bar's 24 points
  and the content keeps its size (windows ordered out at the time are
  fitted when ordered in). The first item's empty title is shown as the
  process name. Key equivalents are labelled with the keys a PC keyboard
  types (AD-9): `Ctrl+` for Command (`Super+` with
  `QUASAR_COMMAND_KEY=super`), `Alt+`, `Shift+`.
- **Context menus**: `NSView`'s `menu`, `menuForEvent:` (the menu by
  default) and `rightMouseDown:`, which shows it at the pointer or
  passes the event up the responder chain.
- **`NSPopUpButton`**: pop-up (the selected item shown with its image
  and title, its state on, the menu opened over the button with that
  item under the pointer) or pull-down (the first item is the title;
  the menu opens below without it). The item methods
  (`addItemWithTitle:`, which moves an existing title to the end,
  `insertItemWithTitle:atIndex:`, `removeItem...`, `selectItem...`,
  `indexOf...`, `itemTitles`, `selectedTag`, `title`, `setTitle:`,
  `sizeToFit`); choosing an item selects it and sends its action, or
  the button's. Items without an action are validated against the
  button's action and target. The cell is an `NSButtonCell`.
- Not done: menus in windows of their own, menus taller than their
  window (not scrolled), alternate items, attributed titles, typing to
  select an item, `NSMenuItem` views, the services and windows menus,
  a global menu (AO-4); `NSColorWell`, the small and mini
  control sizes (kept, drawn as regular), the bezel styles' own shapes.
- **`NSMatrix`** (APPKIT.md A12d, `cocoa/matrix.nc`; header
  `AppKit/NSMatrix.h`): a control holding a grid of cells (row by row) of
  one `cellSize` with `intercellSpacing`, flipped (row 0 at the top). New
  cells are copies of `prototype` or instances of `cellClass`
  (`NSActionCell`; `makeCellAtRow:column:`); `initWithFrame:` makes none
  and has Quasar's cell size of 100 × 17 (the other initializers take the
  prototype's or a new cell's `cellSize`). Rows and columns added,
  inserted, removed (out of range: `NSRangeException`), renewed (cells
  kept where they fit), cells put in or given as rows and columns (one
  for each column or row, else `NSInvalidArgumentException`);
  `cellFrameAtRow:column:`, `getRow:column:forPoint:` (the spacing is no
  cell), `getRow:column:ofCell:`, `cellWithTag:`, `sizeToCells`,
  `autosizesCells` (the bounds shared out; turned off, the cells keep
  that size). Modes: radio (one cell on; `allowsEmptySelection`, YES by
  default in Quasar as in Interface Builder, decides whether the
  selection may be cleared), highlight (a click changes the cell's state
  as a button of its type would), list (selected cells highlighted and
  on; Shift extends from the anchor, by rectangle with `selectionByRect`
  or in reading order, Command toggles one, a drag extends), track (as
  highlight without the highlight). `selectCellAtRow:column:` (-1
  clears), `selectCellWithTag:`, `selectAll:` (not in radio mode),
  `deselectAllCells`, `deselectSelectedCell`, `setState:atRow:column:`
  (on in radio mode selects), `selectedCell(s)`, `selectedRow`,
  `selectedColumn`, `keyCell`. A click released over an enabled cell
  sends `sendAction` (the cell's action to its target if it has one,
  else the matrix's), a double click `sendDoubleAction`; the arrows move
  the key cell (selecting it in radio and list modes), the space bar
  clicks it. The value methods are the selected cell's. Drawn: button
  cells as buttons (the key cell with the focus ring), other cells their
  title, highlighted on the accent colour, the backgrounds when asked.
- Not done (planned): `tabKeyTraversesCells` (kept), editing text cells
  in a matrix, `NSMatrixDelegate`, autoscrolling, tool tips by cell,
  `setSelectionFrom:to:anchor:highlight:`.
- **`NSTokenField`, `NSTokenFieldCell`** (APPKIT.md A12d,
  `cocoa/tokens.nc`; headers `AppKit/NSTokenField.h`,
  `NSTokenFieldCell.h`): a text field (its field editor, delegate,
  notifications, the action on Return) whose value is an array of
  represented objects, drawn as tokens in one line before the text being
  typed. `objectValue` is that array (a copy); `setObjectValue:` takes an
  array, a string (tokenized as typed text, without asking
  `tokenField:shouldAddObjects:atIndex:`), any other object (one token)
  or nil; `setStringValue:` is `setObjectValue:`. `stringValue` is the
  tokens' display strings joined by ", " (Quasar's choice: Apple's
  documentation gives none). Typing a character of
  `tokenizingCharacterSet` (by default `+defaultTokenizingCharacterSet`,
  the comma; set to nil, the default again; not a character set:
  `NSInvalidArgumentException`) makes tokens of the text before it: each
  piece between such characters, trimmed of white space and not empty,
  becomes the delegate's `tokenField:representedObjectForEditingString:`
  (none: the string; nil: no token), then
  `tokenField:shouldAddObjects:atIndex:` may change or refuse them. The
  end of the editing (Return, before the action; Tab; a click elsewhere)
  tokenizes what is left. Delete with nothing typed before the caret
  removes the last token (Quasar's choice). Tokens show
  `tokenField:displayStringForRepresentedObject:` (none or nil: the
  object if a string, else its description) in the style of
  `tokenField:styleForRepresentedObject:`, else `tokenStyle`
  (`NSTokenStyle` 0 to 4, others `NSInvalidArgumentException`; default
  and rounded: a rounded token, squared, plain squared without border,
  none: the text alone). `completionDelay` is kept
  (`+defaultCompletionDelay` is 0 in Quasar, the value the studied nib
  archives).
- Not done (planned): completions
  (`tokenField:completionsForSubstring:indexOfToken:indexOfSelectedItem:`
  is not called), selecting tokens with the mouse or keys, editing a
  token (`tokenField:editingStringForRepresentedObject:`), tokens' menus,
  the delegate's pasteboard methods, drops (the drag types are
  registered, nothing is taken), wrapping tokens to more lines,
  `NSTokenFieldCellDelegate`.
- **`NSSearchField`, `NSSearchFieldCell`** (APPKIT.md A12c,
  `cocoa/search.nc`; headers `AppKit/NSSearchField.h`,
  `NSSearchFieldCell.h`): a text field (its field editor, delegate and
  notifications) with a search button left of the text and a cancel
  button right of it, each 20 points wide; the cancel button shows, and
  takes clicks, only while there is text. `searchButtonCell` and
  `cancelButtonCell` are `NSButtonCell`s aimed at the cell with the
  actions `_searchFieldSearch:` and `_searchFieldCancel:` (the names the
  nibs archive); `resetSearchButtonCell` and `resetCancelButtonCell` put
  them back; a cell that is not an `NSButtonCell` raises. A click released
  over a button sends its cell's action. `searchTextRectForBounds:`,
  `searchButtonRectForBounds:`, `cancelButtonRectForBounds:` (on the cell
  and, from 11.0, the field's `...Bounds` properties).
  Searching (the field's action, the `predicate` binding, the delegate's
  `searchFieldDidStartSearching:` when the string becomes non-empty and
  `searchFieldDidEndSearching:` when it becomes empty) happens on Return,
  a click on either button (cancel clears the text first), each change
  with `sendsSearchStringImmediately`, or with neither that nor
  `sendsWholeSearchString` (an incremental search) 0.25 seconds after the
  last change (Quasar's figure: Apple's documentation gives none); with
  `sendsWholeSearchString` only on Return and the buttons.
  `recentSearches` (strings, most recent first, no two alike; Return and
  the search button add the string), `maximumRecents` (default 255; below
  0 taken as 0), `recentsAutosaveName` (saved in the standard user
  defaults under Quasar's own key `QuasarSearchFieldRecents <name>`).
  `copyWithZone:` aims the copy's buttons at the copy. Drawn by Quasar: a
  magnifier and a cross in a circle.
- Not done (planned): `searchMenuTemplate` and the recents menu,
  `centersPlaceholder`, `NSSearchToolbarItem`, the search field's
  `recentSearches` and `recentsAutosaveName` bindings.

## 7f. AppKit's scroll views, tables and outlines

APPKIT.md A7; `cocoa/scroll.nc` and `cocoa/table.nc`, drawn in QuasarOS's
look (DESKTOP.md DD-6) in the view's effective appearance.

- **`NSView` changes.** `postsFrameChangedNotifications` and
  `postsBoundsChangedNotifications` (both YES by default):
  `NSViewFrameDidChangeNotification` after `setFrameOrigin:`,
  `setFrameSize:` and `setFrame:`, `NSViewBoundsDidChangeNotification`
  after `setBoundsOrigin:`, `setBoundsSize:`, `setBounds:` and
  `translateOriginToPoint:`. `enclosingScrollView`, `scrollPoint:` and
  `scrollRectToVisible:` (through the enclosing clip view).
- **`NSClipView`**: `documentView` (its frame changes are followed),
  `documentRect`, `documentVisibleRect`, `scrollToPoint:` (constrained
  by `constrainBoundsRect:`: the document's edges are not passed; a
  document smaller than the clip view, if not flipped, shows its
  bottom), `drawsBackground`, `backgroundColor`, `copiesOnScroll`
  (kept; the clip view redraws).
- **`NSScroller`**: legacy scrollers 15 points wide
  (`scrollerWidthForControlSize:scrollerStyle:`, `preferredScrollerStyle`
  is legacy; there are no overlay scrollers), `doubleValue`,
  `knobProportion`, `hitPart`, `rectForPart:`, `testPart:`,
  `usableParts`, `scrollerStyle` and `controlSize` (kept). Dragging the
  knob, and a click in the slot that pages towards the click, send the
  action (to the scroll view). No arrow buttons (`NSScrollerIncrementLine`
  and `...DecrementLine` are not used).
- **`NSScrollView`**: `documentView`, `contentView`,
  `hasVerticalScroller`, `hasHorizontalScroller`, `autohidesScrollers`,
  `borderType` (none, line, bezel and groove are drawn as one line),
  `verticalScroller`, `horizontalScroller`, `documentVisibleRect`,
  `contentSize`, `+contentSizeForFrameSize:...` and
  `+frameSizeForContentSize:...`, `lineScroll` (10), `pageScroll` (10:
  the overlap kept when paging), `verticalLineScroll` and
  `verticalPageScroll` (the same values), `drawsBackground`,
  `backgroundColor`, `tile`, `reflectScrolledClipView:`. The wheel (line
  deltas are multiplied by the line scroll; precise deltas are points;
  an event with nothing to scroll is passed on), Page Up and Page Down,
  Home and End scroll, as do `scrollPageUp:`, `scrollPageDown:`,
  `scrollLineUp:`, `scrollLineDown:`, `scrollToBeginningOfDocument:` and
  `scrollToEndOfDocument:`. A document view's `headerView` (a table's) is
  placed in a clip view of its own above the content and follows the
  horizontal scrolling. Not done: rulers, magnification, find bar,
  elastic scrolling, momentum, floating subviews, `scrollsDynamically`,
  the horizontal line and page scroll properties,
  `NSScrollViewWillStartLiveScrollNotification` and the other
  live-scroll notifications.
- **`NSTableView`** (view-based only; an `NSControl`): columns
  (`NSTableColumn`: identifier, title, width with minimum and maximum,
  hidden, `sortDescriptorPrototype`, `resizingMask` (kept: columns are
  not resized by the user or to fit)), `addTableColumn:`,
  `removeTableColumn:`, `moveColumn:toColumn:` (a bad index raises
  `NSRangeException`), `columnWithIdentifier:`. Rows from the data
  source's `numberOfRowsInTableView:`, `rowHeight` (24) and
  `intercellSpacing` (3 x 2) or the delegate's `tableView:heightOfRow:`
  (`noteHeightOfRowsWithIndexesChanged:`). Geometry: `rectOfRow:`,
  `rectOfColumn:`, `frameOfCellAtColumn:row:`, `rowAtPoint:`,
  `columnAtPoint:`, `rowsInRect:`.
  - Views: only the rows in the visible rect have views (an
    `NSTableRowView` each, holding the cell views), made when the table
    is in a view hierarchy and scrolled, and given back for reuse when
    they leave. Cell views come from the delegate's
    `tableView:viewForTableColumn:row:` (which can call
    `makeViewWithIdentifier:owner:` to reuse one, or to make one from the
    nib registered for the identifier, `registerNib:forIdentifier:` (A9d);
    nil for an identifier with neither), else an
    `NSTableCellView` with a label showing the data source's
    `tableView:objectValueForTableColumn:row:`. Row views come from
    `tableView:rowViewForRow:` or are `NSTableRowView`s;
    `tableView:didAddRowView:forRow:` and `...didRemoveRowView:...` are
    sent. `viewAtColumn:row:makeIfNecessary:`,
    `rowViewAtRow:makeIfNecessary:`, `rowForView:`, `columnForView:`,
    `enumerateAvailableRowViewsUsingBlock:`. `reloadData`,
    `noteNumberOfRowsChanged`, `reloadDataForRowIndexes:columnIndexes:`
    (reloads everything visible).
  - Selection: `selectRowIndexes:byExtendingSelection:` (only one row
    without `allowsMultipleSelection`; rows past the end ignored),
    `selectedRowIndexes`, `selectedRow` (the last), `deselectRow:`,
    `deselectAll:`, `selectAll:`, `allowsEmptySelection`; the delegate's
    `selectionShouldChangeInTableView:` and `tableView:shouldSelectRow:`
    are asked for the user's changes; `tableViewSelectionDidChange:` and
    `NSTableViewSelectionDidChangeNotification` when the selection
    changes (not when it is set to what it was). Clicks select; Shift
    extends from the anchor, Command toggles (also deselecting the
    selected row with single selection); a drag extends; the arrows move
    (passing over rows the delegate refuses; Shift extends); Command-A
    selects all; Home and End only scroll. `clickedRow`,
    `clickedColumn`; the action on a click and `doubleAction` on a
    double click, sent to the target. Selected rows are drawn in the
    accent colour while the table is first responder in the key window
    (`emphasized`), otherwise in a muted colour; cell views get
    `backgroundStyle` emphasized.
  - `usesAlternatingRowBackgroundColors`, `gridStyleMask` (vertical and
    horizontal solid lines), `backgroundColor`,
    `selectionHighlightStyle` (regular or none); `style`
    (`NSTableViewStyle`, A12b: kept, and rows drawn full width in every
    style; a value outside 0 to 4 raises `NSInvalidArgumentException`)
    and `effectiveStyle` (automatic resolves to full width, Quasar's
    drawing; Apple's documentation does not give macOS's rule).
  - **`NSTableHeaderView`** (`headerView`; nil for none): the columns'
    titles, the sort indicator; a click in a column with a
    `sortDescriptorPrototype` makes it the first sort descriptor (a
    second click reverses it) and the data source gets
    `tableView:sortDescriptorsDidChange:`; the delegate gets
    `tableView:mouseDownInHeaderOfTableColumn:` and
    `tableView:didClickTableColumn:`. `sortDescriptors` can be set; the
    same descriptors again do not notify.
  - Not done: cell-based tables (`NSCell` data cells), column resizing
    and reordering by the user, editing in place, drag and drop, type
    select, group rows, floating rows, row actions, animations
    (`insertRowsAtIndexes:withAnimation:` and the others), bindings,
    `NSTableViewDiffableDataSource`.
- **`NSOutlineView`** (an `NSTableView`): the data source's
  `outlineView:numberOfChildrenOfItem:`, `outlineView:child:ofItem:`,
  `outlineView:isItemExpandable:` (and
  `outlineView:objectValueForTableColumn:byItem:`); the delegate's
  `outlineView:viewForTableColumn:item:`, `...rowViewForItem:`,
  `...heightOfRowByItem:`, `...shouldExpandItem:`,
  `...shouldCollapseItem:`, `...shouldSelectItem:`,
  `selectionShouldChangeInOutlineView:`. `itemAtRow:`, `rowForItem:`,
  `levelForRow:`, `levelForItem:`, `parentForItem:`, `isItemExpanded:`,
  `isExpandable:`, `expandItem:` and `collapseItem:` (with or without
  their children; nil for every root item), `reloadItem:` (reloads
  everything), `outlineTableColumn` (the first column by default),
  `indentationPerLevel` (16). The disclosure triangle (a click on it,
  with Option for the children too) and the right and left arrows
  (left on a collapsed item selects its parent). The selection follows
  its items when rows come and go.
  `NSOutlineViewItemWillExpandNotification`, `...DidExpand...`,
  `...WillCollapse...`, `...DidCollapse...` (the item under
  `NSObject` in the user info; the did-notifications after the rows
  have changed) and `NSOutlineViewSelectionDidChangeNotification`, also
  sent to the delegate's matching methods. Not done: autosaving the
  expanded items, `NSTreeController`, drag and drop.

## 7g. AppKit's layout, containers and controllers

APPKIT.md A7; `cocoa/lsolve.nc`, `cocoa/layout.nc`, `cocoa/container.nc`
and `cocoa/controller.nc`, drawn in QuasarOS's look (DESKTOP.md DD-6).

- **The solver** (`cocoa/lsolve.nc`): a dense simplex over the layout's
  variables with Bland's rule, the priorities solved lexicographically
  (required constraints first, then each lower priority in turn without
  undoing a higher one's result). Required constraints that cannot all
  hold are broken in the order they were added, and the layout reports
  which. It is Quasar's own, written from the documented behaviour (no
  other solver's code was read).
- **`NSLayoutConstraint`**:
  `constraintWithItem:attribute:relatedBy:toItem:attribute:multiplier:constant:`
  (left, right, top, bottom, leading, trailing, width, height, centerX,
  centerY, lastBaseline (`NSLayoutAttributeBaseline`) and firstBaseline
  (A12b); leading and trailing are left and right: left-to-right only),
  `active`, `activateConstraints:`, `deactivateConstraints:`,
  `constant`, `priority`, `identifier`, the items, attributes, relation
  and multiplier, `description`. Activating installs on the nearest
  common ancestor (none: `NSGenericException`); a margin attribute, a non-view item, a required priority changed on an
  installed constraint, raise `NSInvalidArgumentException` or
  `NSInternalInconsistencyException` as documented.
- **Anchors**: `NSLayoutXAxisAnchor`, `NSLayoutYAxisAnchor` and
  `NSLayoutDimension` from NSView's `leadingAnchor` ... `centerYAnchor`,
  `firstBaselineAnchor` and `lastBaselineAnchor` (y anchors);
  the equal, at-least and at-most constraints with constants and (for
  dimensions) multipliers. Mixing axes raises.
- **`NSView`**: `translatesAutoresizingMaskIntoConstraints` (a view that
  translates keeps its frame, fixed relative to its superview),
  `constraints`, `addConstraint(s):`, `removeConstraint(s):`,
  `intrinsicContentSize` (`NSViewNoIntrinsicMetric`; controls: their
  cell's size; text fields: their text, an editable one with no width;
  image views, sliders, steppers, segmented controls, pop-up buttons,
  progress indicators), `invalidateIntrinsicContentSize`, content
  hugging (250) and compression resistance (750) priorities per
  orientation, `needsLayout`, `layout`, `layoutSubtreeIfNeeded`,
  `needsUpdateConstraints`, `updateConstraints`,
  `updateConstraintsForSubtreeIfNeeded`, `fittingSize` (the smallest
  size the constraints allow), `requiresConstraintBasedLayout` (NO).
  Baselines (A12b): `firstBaselineOffsetFromTop`,
  `lastBaselineOffsetFromBottom` and `baselineOffsetFromBottom` (the
  last); 0 for a view without text (its first baseline its top, its last
  its bottom, as `NSView` documents). Text fields, buttons of every type
  and pop-up buttons draw one line of their cell's font centred in their
  bounds, so their baselines are that line's: half the height down, less
  half the line's height, plus its ascent ("Xg" measured in the cell's
  font; a title drawn by a fallback font of other metrics sits a little
  off it). In the solver a baseline is the top plus half the height plus
  a constant, so it follows the solved height. A class that overrides
  either offset is asked when a layout starts (the value then held for
  that layout). `viewForFirstBaselineLayout` and
  `viewForLastBaselineLayout` are not provided.
  `NSWindow`: `layoutIfNeeded`, `updateConstraintsIfNeeded`; a window
  lays out before it displays. The layout root is a window's content
  view (sized by the window: constraints do not size windows) or the
  topmost view. Frames are rounded to whole points by their edges.
  Unsatisfiable constraints are logged as AppKit logs them ("Unable to
  simultaneously satisfy constraints ...") and one is broken. Not done:
  the visual format language, layout guides and margins,
  alignment rects, multi-line text fields' baselines (their first and
  last line are one line's, centred), right-to-left, ambiguity checks, animation.
- **`NSStackView`**: `stackViewWithViews:`, `arrangedSubviews`,
  `addArrangedSubview:`, `insertArrangedSubview:atIndex:`,
  `removeArrangedSubview:` (the view stays a subview; removing it from
  the superview also takes it out), `orientation`
  (`NSUserInterfaceLayoutOrientation`), `alignment` (top, bottom,
  centerY, and since A12b firstBaseline and lastBaseline (each view's
  baseline on the first's) in a row; leading, trailing, left, right,
  centerX in a column; other values align nothing), `spacing` (8), `distribution` (gravity
  areas, fill, fill equally, fill proportionally, equal spacing, equal
  centering), `edgeInsets`, `detachesHiddenViews` (YES),
  `setCustomSpacing:afterView:` and `customSpacingAfterView:`
  (`NSStackViewSpacingUseDefault`), hugging priorities per orientation
  (Quasar's default 249: with room to spare, a gravity-areas stack
  leaves the space at its end). The stack makes and installs its own
  constraints, remade before a layout after a change. Not done: gravity
  areas other than the leading one (`addView:inGravity:`), the
  delegate, visibility priorities, clipping resistance.
- **`NSSplitView`** (flipped): `vertical` (NO: one above another),
  `dividerStyle` (thick and pane splitter 9 points, thin 1),
  `dividerThickness`, `dividerColor`, `adjustSubviews` (in proportion;
  subviews added or removed are fitted before the next layout or
  drawing), `setPosition:ofDividerAtIndex:` (not asking the delegate),
  `minPossiblePositionOfDividerAtIndex:`,
  `maxPossiblePositionOfDividerAtIndex:`, `isSubviewCollapsed:`,
  `drawDividerInRect:`. Dragging a divider (with the resize cursors)
  asks the delegate's constrain methods; dragged more than half way past
  a limit towards a subview the delegate lets collapse, the subview
  collapses (hidden). A resize goes to the delegate's
  `splitView:resizeSubviewsWithOldSize:`, or to the subviews its
  `splitView:shouldAdjustSizeOfSubview:` allows, or `adjustSubviews`.
  `NSSplitViewWillResizeSubviewsNotification` and
  `...DidResizeSubviewsNotification` (no user info), also sent to the
  delegate. Not done: holding priorities, `arrangesAllSubviews` NO,
  autosaving, divider double-clicks, `NSSplitViewController`.
- **`NSTabView`** and **`NSTabViewItem`**: the items (add, insert,
  remove, by index, by identifier, at a point), `selectedTabViewItem`,
  the select methods (first, last, next, previous, by index or
  identifier), `tabViewType` (top tabs; no tabs with a bezel, a line or
  no border; tabs on the left, bottom or right raise), `contentRect`,
  `minimumSize`, `font`, `drawsBackground`, the delegate's
  should/will/did select and number-changed methods; a click on a tab
  selects it. The selected item's view fills the content rectangle. An
  item has an identifier, a label, a view or a view controller
  (`tabViewItemWithViewController:` takes its title), its tab view and
  state. Not done: tab keyboard navigation, images, truncation,
  `NSTabViewController`.
- **`NSViewController`** (an `NSResponder`): `view` (loaded on first use:
  `loadView`, then `viewDidLoad`; `NSViewController`'s own `loadView`
  loads its nib with the controller as File's Owner (APPKIT.md A9d), and
  raises `NSInternalInconsistencyException` without one or when the nib
  does not load), `isViewLoaded`, `title`,
  `representedObject`, `nibName`, `nibBundle`, `preferredContentSize`,
  child view controllers (add, insert, remove, parent). It is its
  view's next responder. `viewWillAppear` and `viewDidAppear` when its
  view joins a visible window's hierarchy or the window is ordered in;
  `viewWillDisappear` and `viewDidDisappear` when it leaves or the
  window is ordered out. Not done: presentations, segues, storyboards,
  `viewWillLayout`/`viewDidLayout`.
- **`NSWindowController`** (an `NSResponder`): `initWithWindow:`,
  `window` (a window nib is loaded, its owner as File's Owner, A9d),
  `showWindow:`,
  `close`, `isWindowLoaded`, `windowNibName`, `owner`, `document`
  (kept; no `NSDocument`), `windowTitleForDocumentDisplayName:`,
  `contentViewController`; the window's `windowController` and next
  responder. `NSWindow`: `contentViewController` (the view becomes the
  content view, the content is sized to it, the controller's title is
  the window's) and `windowWithContentViewController:` (titled,
  closable, miniaturizable, resizable).

## 7h. AppKit's text system (TextKit 1)

APPKIT.md A7; `cocoa/textstore.nc` (the model) and `cocoa/textview.nc`
(the views), over CoreText's frame setter (§7a: Pango lines and the
paragraph styles), drawn in QuasarOS's look (DESKTOP.md DD-6).

- **`NSTextStorage`** (an `NSMutableAttributedString`): every mutating
  method records its change (`edited:range:changeInLength:` with
  `NSTextStorageEditedCharacters` and/or `NSTextStorageEditedAttributes`);
  outside `beginEditing`/`endEditing` (nesting) a change is processed at
  once, otherwise at the outermost `endEditing` (an unbalanced one raises
  `NSInternalInconsistencyException`). Processing sends the delegate's
  `textStorage:willProcessEditing:range:changeInLength:`, posts
  `NSTextStorageWillProcessEditingNotification`, sends
  `...didProcessEditing:...`, posts
  `NSTextStorageDidProcessEditingNotification` and tells its layout
  managers; `editedMask`, `editedRange` (in the new text) and
  `changeInLength` describe the accumulated changes meanwhile.
  `layoutManagers`, `addLayoutManager:` (not a layout manager:
  `NSInvalidArgumentException`), `removeLayoutManager:`, `processEditing`.
- **`NSTextContainer`**: `initWithSize:` (and `initWithContainerSize:`;
  `init`: 10,000,000 square), `size`, `lineFragmentPadding` (5),
  `widthTracksTextView`, `heightTracksTextView`, `layoutManager`,
  `textView`. Rectangular only (no exclusion paths).
- **`NSLayoutManager`**: the text storage, the text containers (add,
  insert, remove; not a container or beyond the end raise), the
  delegate's `layoutManager:didCompleteLayoutForTextContainer:atEnd:`,
  `firstTextView`, `defaultLineHeightForFont:` (ascent + descent +
  leading). The text is laid out on demand in the first container, its
  lines wrapped at the container width less twice the padding; a later
  container gets no text (Quasar uses one per layout manager). One glyph
  per UTF-16 code unit (glyph and character indices are the same:
  `numberOfGlyphs` is the length; Pango shapes, and no glyph IDs are
  exposed). Each line is a line fragment (the container's width by the
  line's height); a text that is empty or ends with a paragraph separator
  has an extra line fragment as high as the end font's default line
  height. `glyphRangeForTextContainer:`, `usedRectForTextContainer:`,
  `extraLineFragmentRect`/`UsedRect`/`TextContainer`,
  `lineFragmentRectForGlyphAtIndex:effectiveRange:` and `...UsedRect...`
  (beyond the text: `NSRangeException`),
  `textContainerForGlyphAtIndex:effectiveRange:`,
  `locationForGlyphAtIndex:`, `boundingRectForGlyphRange:inTextContainer:`,
  `glyphIndexForPoint:inTextContainer:` (with the fraction),
  `characterIndexForPoint:...fractionOfDistanceBetweenInsertionPoints:`,
  the index and range conversions, `ensureLayoutFor...`,
  `invalidateLayoutForCharacterRange:actualCharacterRange:`,
  `invalidateDisplayFor...`, `drawBackgroundForGlyphRange:atPoint:` (the
  background colour attribute) and `drawGlyphsForGlyphRange:atPoint:`.
  `allowsNonContiguousLayout` is kept; layout is always contiguous. Not
  done: temporary attributes, glyph generation and substitution,
  hyphenation, invisible characters, attachments, TextKit 2
  (`NSTextLayoutManager`).
- **`NSText`** and **`NSTextView`** (flipped): `initWithFrame:` makes the
  storage, layout manager and container (as wide as the frame, its width
  following the view); `initWithFrame:textContainer:`; `textContainer`,
  `layoutManager`, `textStorage`, `textContainerInset`,
  `textContainerOrigin`. `string`, `setString:` (the typing attributes;
  not undoable), `replaceCharactersInRange:withString:`,
  `selectedRange` (beyond the text: `NSRangeException`), `font`,
  `textColor`, `alignment` (as attributes of the whole text and the
  typing attributes; with `richText` NO the ranged setters apply to all
  of it), `backgroundColor`, `drawsBackground`, `editable`, `selectable`,
  `insertionPointColor`, `typingAttributes` (the user font at 12 points,
  the text colour, the default paragraph style; a selection the user
  makes takes the attributes before it), `delegate`, `minSize`,
  `maxSize`, `verticallyResizable` (YES: the height follows the text) and
  `horizontallyResizable`, `sizeToFit`, `scrollRangeToVisible:`,
  `characterIndexForInsertionAtPoint:`, `+scrollableTextView` (a scroll
  view with a vertical scroller and a text view that follows the clip
  view's width by its autoresizing mask; in a clip view a text view is at
  least the clip view's height, Quasar's choice).
- **Editing**: `keyDown:` sends `interpretKeyEvents:` (NSResponder's maps
  each key to the standard binding's selector, sent with
  `doCommandBySelector:`, or inserts its characters with `insertText:`).
  The bindings (Apple's "Text System Defaults and Key Bindings"): the
  arrows (Shift extends, Option by words or paragraphs, Command to the
  line or document ends), Home and End (scrolling), Page Up and Down
  (scrolling; Option moves a page), Delete and forward delete (Option by
  words, Command to the line start), Return and Enter, Tab and Shift-Tab,
  Escape (`cancelOperation:`), Control-A, E, F, B, N, P (Shift extends),
  D, H, K and T; other Command and Control keys and function keys send
  `noop:`. The text view implements the moves (`moveLeft:` ...
  `moveParagraphForwardAndModifySelection:`, the
  `NSStandardKeyBindingResponding` methods `NSResponder.h` lists), the
  deletions (`deleteBackward:` ... `deleteToEndOfParagraph:`, which at a
  paragraph's end deletes the separator), `insertNewline:`,
  `insertTab:` (and their `...IgnoringFieldEditor:` forms),
  `transpose:`, `selectAll:`, `selectWord:`, `selectLine:`,
  `selectParagraph:`, `copy:`, `cut:`, `paste:` and `delete:` (plain text
  on the general pasteboard); the delegate's
  `textView:doCommandBySelector:` may take a command first, and what the
  view does not implement goes along the responder chain (a scroll view
  scrolls). Command-A, C, X, V, Z and Shift-Command-Z are handled by the
  view itself when no menu item took them (Quasar's choice, as for text
  fields). Each change asks `shouldChangeTextInRange:replacementString:`
  (NO when not editable; the first change of an editing session asks the
  delegate's `textShouldBeginEditing:` and posts
  `NSTextDidBeginEditingNotification`; then the delegate's
  `textView:shouldChangeTextInRange:replacementString:`) and ends with
  `didChangeText` (`NSTextDidChangeNotification`). Resigning first
  responder ends the session (`textShouldEndEditing:` may refuse;
  `NSTextDidEndEditingNotification`). Selection changes post
  `NSTextViewDidChangeSelectionNotification` (user info
  `NSOldSelectedCharacterRange`). Each notification also goes to the
  delegate's method.
- **Undo** (`allowsUndo`, NO by default: Quasar's choice): each change
  registers its inverse with the view's `undoManager`; consecutive typing
  at the insertion point is one action ("Typing"), ended by another
  change, a selection the user makes or an undo; undoing selects the
  restored text. `NSResponder`'s `undoManager` asks the next responder;
  `NSWindow`'s is its delegate's `windowWillReturnUndoManager:` or its
  own, and it answers `undo:` and `redo:` (a beep with nothing to undo).
- **Mouse**: a click places the insertion point, a Shift-click extends,
  a drag selects, a double click a word and a triple click a paragraph
  (a drag then extends by words or paragraphs).
- **Drawing**: the background, the background colour attribute, the
  selection (`selectedTextBackgroundColor` in the key window, the
  unemphasized colour otherwise), the glyphs and a steady insertion point
  when editable, first responder and in the key window.
- Not done: the field editor (text fields keep their own, §7e), rulers,
  the font and colour panels, rich-text pasteboard types, drag and drop,
  spelling and grammar, completion, marked text and
  `NSTextInputClient`, links and attachments, smart quotes, find,
  multiple selections, selection affinity and granularity methods,
  right-to-left caret movement, autoscrolling while dragging, a blinking
  insertion point, `insertBacktab:` (a beep).

## 7i. AppKit's panels, alerts and sheets

APPKIT.md A8; `cocoa/modal.nc` and `cocoa/alert.nc`.

- **Modal loops**: `runModalForWindow:` makes the window key, orders it
  in and sends the events it takes in `NSModalPanelRunLoopMode` (timers
  and sources of the default mode wait) until it is stopped; it returns
  the stop's response and leaves the window in place. `stopModal`
  (`NSModalResponseStop`) and `stopModalWithCode:` take effect when the
  event being handled is done (from a timer: after the next event, as
  AppKit documents); `abortModal` (`NSModalResponseAbort`) wakes the loop
  at once. With no loop they do nothing. Loops nest. `modalWindow`.
  A nil window, or not a window, raises `NSInvalidArgumentException`.
- **Termination while modal** (since REAL_APPLICATIONS.md R4d):
  `preventsApplicationTerminationWhenModal` (YES by default, as
  documented). While a window that has it runs an application-modal loop
  or is attached as a sheet, `terminate:` does nothing, without asking the
  delegate; Quasar logs the warning `terminate: refused: a modal window or
  sheet is open that prevents termination` (Quasar's choice: Apple does
  not say what a user sees). A window set to NO lets termination go on to
  `applicationShouldTerminate:`.
- **Modal sessions**: `beginModalSessionForWindow:`, then
  `runModalSession:` sends the events already queued (without waiting)
  and answers `NSModalResponseContinue` until the session is stopped
  (then the stop's response), `endModalSession:`. Sessions end innermost
  first: running or ending another raises `NSInvalidArgumentException`
  (Quasar's choice). With the AD-10 script, a `runModalSession:` that
  finds no event takes the script's next line (a user acting while the
  program polls; a comment line is such a user doing nothing).
- **What a modal window blocks**: while a loop or a session runs, a mouse
  down, key down or scroll for another window is dropped (with a beep
  but for scrolls) unless that window is a panel that `worksWhenModal`
  or a sheet of the modal window; mouse ups and moves, key ups and other
  events pass.
- **Sheets**: `beginSheet:completionHandler:` places the sheet centred at
  the top of the window's content, orders it in and makes it key (the
  window stays main); the window then drops mouse downs and scrolls. One
  sheet at a time: a second waits and is shown after the first ends.
  `endSheet:` (`NSModalResponseStop`) and `endSheet:returnCode:` order
  the sheet out, make the window key, send the delegate's
  `windowDidEndSheet:` and post `NSWindowDidEndSheetNotification`, then
  call the handler with the code (`windowWillBeginSheet:` and
  `NSWindowWillBeginSheetNotification` come before a sheet is shown).
  A waiting sheet that is ended is taken out and its handler called.
  `attachedSheet`, `sheets`, `sheetParent`, `isSheet`. A nil sheet, the
  window itself, a sheet already shown or a sheet's own sheet raise
  `NSInvalidArgumentException`.
- **`NSPanel`**: cannot become main; `floatingPanel` (the level
  `NSFloatingWindowLevel`, else normal), `worksWhenModal`,
  `becomesKeyOnlyIfNeeded` (a click makes it key only on a view that
  `needsPanelToBecomeKey`: text fields and text views, Quasar's choice).
  `NSWindow`'s `worksWhenModal` is NO.
- **`NSAlert`**: `messageText` and `informativeText` (empty when new,
  Quasar's choice), `alertStyle` (kept; the drawing does not change),
  `icon` (else the application's icon), `accessoryView`,
  `showsSuppressionButton` and `suppressionButton` (a check box titled
  "Do not show this message again"), `buttons` and `addButtonWithTitle:`
  (tags 1000 up: `NSAlertFirstButtonReturn`...; the first button has
  Return, "Cancel" Escape, "Don't Save" Command-D), `window` (a titled
  `NSPanel`), `layout`, `runModal` (centred, run modally, ordered out;
  with no buttons an "OK" is added), `beginSheetModalForWindow:
  completionHandler:` (the alert is kept until a button ends the sheet),
  `alertWithError:` (the localized description and recovery suggestion).
  The layout: 420 points wide (wider for wide buttons or a wide accessory
  view), 20-point margins, the 48-point icon at the top left, the bold
  13-point message and the 11-point informative text wrapped beside it,
  then the accessory view and the suppression check box, and the buttons
  at the bottom right, the first rightmost, at least 80 points wide.
- **The window system** (§7d): a sheet's `GtkWindow` is transient for its
  parent's and modal; a window running a modal loop is modal (and
  transient for the main window).
- Not done: critical sheets, sheets of sheets, the legacy
  `beginSheet:modalForWindow:modalDelegate:didEndSelector:contextInfo:`,
  `window:willPositionSheet:usingRect:`, `hidesOnDeactivate`, modal
  sessions from other threads, the alert's help button, delegate and the
  error's recovery options and attempter, a caution badge for critical
  alerts.

A8b adds the file panels, NSWorkspace and frame autosave
(`cocoa/filepanel.nc`, `cocoa/workspace.nc`, `cocoa/window.nc`):

- **`NSSavePanel` and `NSOpenPanel`**: answered by GTK's
  `GtkFileDialog` (GTK 4.10 or later, looked up when first used; modal,
  and transient for the window of a sheet), or with the offscreen backend
  by the AD-10 script: `choose PATH...` (relative paths in
  `directoryURL`) or `cancel`. The script's answer is checked as the
  dialog would: an open panel's paths must exist, a directory needs
  `canChooseDirectories`, a file `canChooseFiles`, more than one path
  `allowsMultipleSelection`; a save panel takes one path whose directory
  exists, and a name without one of `allowedFileTypes` gets the first
  appended. A refused answer, or an answer when no panel waits, stops the
  script (status 2). With neither a dialog nor a script the panel is
  cancelled with a warning. `runModal` waits (input events for the
  application's windows are dropped) and returns `NSModalResponseOK` or
  `NSModalResponseCancel`; `beginSheetModalForWindow:completionHandler:`
  and `beginWithCompletionHandler:` return at once and the handler is
  called on the main queue (nil raises `NSInvalidArgumentException`). One
  panel waits at a time (another raises
  `NSInternalInconsistencyException`, Quasar's choice). After OK: `URL`,
  `URLs`, `directoryURL` (the chosen path's directory) and a save panel's
  `nameFieldStringValue`. Defaults (Quasar's choices): the home
  directory, an empty name and message, the prompt "Save" or "Open",
  `canCreateDirectories` YES for a save panel; `canChooseFiles` YES.
  The panel is not drawn by Quasar, so `attachedSheet` stays nil.
- **`NSWorkspace`**: `sharedWorkspace`, `openURL:`, `openFile:` and
  `URLForApplicationToOpenURL:` over GIO (`libgio-2.0.so.0`, loaded with
  `dlopen`): the default handler of the file's content type or the URL's
  scheme, from the desktop's MIME associations (`mimeapps.list`); the
  application's URL is its desktop entry's file URL. nil raises
  `NSInvalidArgumentException`; no handler answers NO or nil.
  `fullPathForApplication:` (REAL_APPLICATIONS.md R3) is the first
  `NAME.app` directory in Quasar's applications search path (the
  directories `quasar list` scans, in order), or nil, as Apple documents
  for an application it cannot find; a name with a `/` gives nil.
  `noteFileSystemChanged:`, `noteFileSystemChanged` and the function
  `NSUpdateDynamicServices` do nothing: Quasar has no Finder or Services
  menu to tell.
- **Frame autosave**: `setFrameAutosaveName:` (NO when another window
  has the name; restores a saved frame, else saves the current one),
  `frameAutosaveName`, `saveFrameUsingName:`, `setFrameUsingName:` and
  `setFrameUsingName:force:`, `+removeFrameUsingName:`,
  `stringWithSavedFrame` and `setFrameFromString:` (the frame and the
  screen's visible frame, 8 numbers; other strings change nothing; the
  frame leaves out Quasar's in-window menu bar, as macOS's has only the
  title bar, so a frame restored before the bar comes does not grow: since
  REAL_APPLICATIONS.md R4d). The
  frame is saved in the user defaults under `NSWindow Frame NAME`
  (Quasar's choice of key) whenever a named window moves or is resized. A
  window that is not resizable keeps its size (its top left is placed)
  unless forced. `NSWindowController`'s `windowFrameAutosaveName` is given
  to its window.
- Not done: `allowedContentTypes` (no `UTType`), the panels' delegate,
  accessory views and tag names, `showsHiddenFiles` and
  `canCreateDirectories` reaching GTK's dialog (kept only), files and
  directories in one GTK dialog, NSWorkspace's notifications, running
  applications, icons and `openURLs:withApplicationAtURL:...`.

A8c adds documents (`cocoa/document.nc`):

- **`NSDocumentController`**: the document types come from the main
  bundle's `CFBundleDocumentTypes` (`CFBundleTypeName`,
  `CFBundleTypeExtensions`, `CFBundleTypeRole`, `NSDocumentClass`); a
  subclass may answer them itself. The first instance made is the shared
  one. `documents`, `addDocument:`, `removeDocument:`, `currentDocument`
  (the main window's), `documentForWindow:`, `documentForURL:`,
  `hasEditedDocuments`, `documentClassNames`, `defaultType` (the first
  Editor type), `documentClassForType:`, `displayNameForType:`,
  `fileExtensionsFromType:`, `typeForContentsOfURL:error:` (by extension,
  any case), `makeUntitledDocumentOfType:error:`,
  `makeDocumentWithContentsOfURL:ofType:error:`,
  `openUntitledDocumentAndDisplay:error:`,
  `openDocumentWithContentsOfURL:display:completionHandler:` (a document
  already open is shown again), `URLsFromRunningOpenPanel`,
  `newDocument:` and `openDocument:`. A document-based application (its
  Info.plist names a document class) gets an untitled document after
  `applicationDidFinishLaunching:` unless the delegate's
  `applicationShouldOpenUntitledFile:` says NO (its
  `applicationOpenUntitledFile:` is used when it has one).
- **`NSDocument`**: `fileURL`, `fileType`, `displayName` (the file's
  name, or "Untitled", "Untitled 2", ... numbered as documents are first
  named; Quasar shows the extension), the change count
  (`updateChangeCount:`, `isDocumentEdited`; done and redone add one,
  undone takes one, cleared clears), the undo manager (its closed
  top-level groups, undos and redos count as changes), window
  controllers (`addWindowController:`, `makeWindowControllers`: a window
  controller for `windowNibName` with the document as owner (A9d), `showWindows`, `windowForSheet`), reading
  and writing (`readFromURL:`/`writeToURL:` go through
  `readFromData:ofType:error:`/`dataOfType:error:`, whose defaults raise
  `NSInternalInconsistencyException`), `saveToURL:ofType:
  forSaveOperation:` (`error:` and `completionHandler:` forms),
  `revertToContentsOfURL:ofType:error:`, `prepareSavePanel:`, the actions
  `saveDocument:`, `saveDocumentAs:`, `saveDocumentTo:` (the save panel as
  a sheet of the document's window, else modal) and
  `revertDocumentToSaved:` (asks "Revert"/"Cancel"),
  `canCloseDocumentWithDelegate:shouldCloseSelector:contextInfo:` and
  `close`. Closing the document's last window (or one whose controller
  `shouldCloseDocument`) while it is edited asks with a sheet: "Save",
  "Cancel", "Don't Save". Errors are shown with an alert.
- **`NSWindowController`** keeps the window's title
  (`windowTitleForDocumentDisplayName:`, `synchronizeWindowTitleWithDocumentName`)
  and edited state (`setDocumentEdited:`, `NSWindow`'s `documentEdited`)
  in step with its document. The responder chain reaches a window's
  controller and its document after the window's delegate, and the shared
  document controller after NSApp's delegate.
- Not done: autosaving and versions, file coordination, the recent
  documents list and Open Recent, printing, `NSFileWrapper`,
  `fileModificationDate`, the selector forms of saving and of running
  panels, `closeAllDocuments...` and reviewing unsaved documents when the
  application terminates, duplicate/move/rename/lock, UTIs
  (`LSItemContentTypes`), the document's own `readableTypes`.

A8d adds drag and drop between the views of an application
(`cocoa/drag.nc`):

- **`NSView`**: `registerForDraggedTypes:` (added to those registered
  before), `unregisterDraggedTypes`, `registeredDraggedTypes`,
  `beginDraggingSessionWithItems:event:source:` (no items, a nil source,
  a view without a window or a session already running raise).
- **`NSDraggingItem`** (`initWithPasteboardWriter:` with a string or a
  URL, `item`, `draggingFrame`, `setDraggingFrame:contents:`; the image
  is kept, not drawn) and **`NSDraggingSession`**
  (`draggingPasteboard`, `draggingSequenceNumber`, `draggingLocation` in
  screen coordinates).
- The items are written to the drag pasteboard (`NSPasteboardNameDrag`)
  with `writeObjects:`, which now keeps every object it wrote: the first
  of each type answers `stringForType:`/`dataForType:`, and
  `readObjectsForClasses:options:` answers all of them in order until
  the next clear or until the program sets data itself.
- Until the left button goes up the session takes the mouse's drags and
  its up (Escape cancels). The destination is the frontmost view under
  the pointer that registered a type on the pasteboard (or a superview
  that did): in any window of the application with the offscreen backend
  (their frames are known), in the window the drag is in with GTK. The
  source gets `draggingSession:willBeginAtPoint:`, `movedToPoint:`,
  `endedAtPoint:operation:` and is asked
  `sourceOperationMaskForDraggingContext:` (within the application); the
  destination gets `draggingEntered:`, `draggingUpdated:`,
  `draggingExited:`, `prepareForDragOperation:` (YES when not
  implemented), `performDragOperation:` (NO when not implemented),
  `concludeDragOperation:` and `draggingEnded:` with an
  `NSDraggingInfo` (`draggingPasteboard`, `draggingLocation` in its
  window, `draggingSource`, `draggingSourceOperationMask`,
  `draggingDestinationWindow`, `draggingSequenceNumber`,
  `numberOfValidItemsForDrop`). The operation is the destination's
  answer within the source's mask (the first of Copy, Link, Generic,
  Private, Move, Delete); None when a step said NO.
- Not done (planned): drags between applications and between an
  application's windows on the desktop (GTK's drag and drop); the
  dragging image; `NSWindow` as a destination; dragging formations,
  enumerating dragging items, spring-loading, file promises, the
  deprecated `dragImage:...`; drops into text fields and text views.

## 7j. Cocoa bindings (APPKIT.md A11a, A11b, A11c, AD-14)

`cocoa/bindings.nc` and `objc/ftransform.nc`; headers
`AppKit/NSKeyValueBinding.h` and `Foundation/NSValueTransformer.h`.

- `-[NSObject bind:toObject:withKeyPath:options:]` observes the key
  path (F6b's key-value observing) and sets the bound object from it at
  once and at every change; `unbind:`; `infoForBinding:`
  (`NSObservedObjectKey`, `NSObservedKeyPathKey`, `NSOptionsKey`, the
  options as given); `exposedBindings` (Quasar's bindings that apply to
  the object, and those `+exposeBinding:` adds for its class and
  superclasses); `valueClassForBinding:`. A nil name, object or key path,
  or an `NSValueTransformerName` with no transformer, raises
  `NSInvalidArgumentException`; an undefined key raises
  `NSUndefinedKeyException` from key-value coding.
- What each binding sets: `value` (a text field's object value, a
  button's state, a slider's, stepper's or progress indicator's double
  value, an image view's image, a text view's string), `hidden`
  (`hidden2` ... ORed), `enabled` and `editable` (`enabled2` ... ANDed),
  `title`, `toolTip`, `maxValue`, `minValue`; any other name is
  NSObject's default, `setValue:forKey:`. The value of a text field or
  text view is set back with `setValue:forKeyPath:` when editing ends
  (at each change with `NSContinuouslyUpdatesValue`), of a button,
  slider or stepper when it sends its action.
- The options: `NSValueTransformer` and `NSValueTransformerName`
  (reversed when set back, if the transformer allows it),
  `NSNullPlaceholder` (a text field shows it as its placeholder), the
  placeholders for `NSNoSelectionMarker`, `NSMultipleValuesMarker` and
  `NSNotApplicableMarker`, `NSConditionallySetsEditable` and
  `NSConditionallySetsEnabled`, `NSAllowsEditingMultipleValuesSelection`,
  `NSValidatesImmediately` (`validateValue:forKeyPath:error:` first; a
  refused value is logged and the view shows the model again),
  `NSRaisesForNotApplicableKeys` (kept, for A11c's controllers).
- `NSValueTransformer`: `+setValueTransformer:forName:`,
  `+valueTransformerForName:` (a registered one, else an instance of the
  subclass of that name, registered), `+valueTransformerNames`,
  `+transformedValueClass`, `+allowsReverseTransformation`,
  `transformedValue:`, `reverseTransformedValue:`; `NSNegateBoolean`,
  `NSIsNil`, `NSIsNotNil`, `NSKeyedUnarchiveFromData`.
- Key-value validation (Foundation): `validateValue:forKey:error:`
  (`validate<Key>:error:` when the object has it, else YES),
  `validateValue:forKeyPath:error:`.
- (A11b, `cocoa/bindctl.nc`) `NSController`: `objectDidBeginEditing:`,
  `objectDidEndEditing:` (the editors it keeps), `isEditing`,
  `commitEditing` (YES when every editor that answers `commitEditing`
  agrees), `discardEditing`.
- (A11b) `NSUserDefaultsController`: `+sharedUserDefaultsController`
  (the standard user defaults, no initial values),
  `initWithDefaults:initialValues:` (nil: the standard user defaults),
  `init`, `defaults`, `initialValues`, `appliesImmediately` (YES by
  default), `hasUnappliedChanges` (key-value observable), `values`,
  `save:`, `revert:`, `revertToInitialValues:`. `values` is a proxy,
  key-value coding and observing compliant: a key's value is its
  unapplied change, else the defaults' value, else its initial value
  (Quasar keeps the initial values in the controller, not in the
  defaults). A value set through it is written to the defaults at once
  (nil removes the key), or kept until `save:` when the controller does
  not apply immediately (`revert:` drops it). Its observers hear of its
  own changes and of the defaults' (`NSUserDefaultsDidChangeNotification`,
  each key it has answered whose value is now different).
  `revertToInitialValues:` drops the changes and removes the initial
  values' keys from the defaults. In nibs, the controller Interface
  Builder places (`NSSharedInstance`) is the shared one; another (A11c:
  Sparkle's permission prompts have one, bound to nothing) is a new
  controller for the standard user defaults, `NSAppliesImmediately` read.
- (A11b, Foundation) `NSUserDefaultsDidChangeNotification`, posted
  (object: the defaults) when a value is set or removed and when a
  persistent or volatile domain is set or removed; not for
  `registerDefaults:`.
- (A11c, `cocoa/arrayctl.nc`) `NSObjectController`: `initWithContent:`,
  `content`, `selection`, `selectedObjects`, `objectClass` (an
  `NSMutableDictionary` when none is set), `newObject`, `isEditable`
  (YES by default), `automaticallyPreparesContent` with
  `prepareContent`, `canAdd`, `canRemove`, `add:`, `addObject:`,
  `remove:`, `removeObject:`. `selection` is a proxy, key-value coding
  and observing compliant, for the selected objects:
  `NSNoSelectionMarker` with none, the value with one, the common value
  or `NSMultipleValuesMarker` with several; a value set through it is
  set on every selected object; its observers hear when the selection
  changes and when a selected object's value changes.
- (A11c) `NSArrayController`: `arrangedObjects` (the content filtered by
  `filterPredicate` and sorted by `sortDescriptors`), `arrangeObjects:`,
  `rearrangeObjects`, `selectionIndexes`, `setSelectionIndexes:`,
  `selectionIndex`, `setSelectionIndex:`, `setSelectedObjects:`,
  `addObjects:`, `removeObjects:`, `insertObject:atArrangedObjectIndex:`,
  `removeObjectAtArrangedObjectIndex:`,
  `removeObjectsAtArrangedObjectIndexes:`, `insert:`, `canInsert`,
  `selectNext:`, `selectPrevious:`, `canSelectNext`, `canSelectPrevious`;
  the flags `avoidsEmptySelection`, `preservesSelection`,
  `selectsInsertedObjects`, `clearsFilterPredicateOnInsertion` (YES by
  default), `alwaysUsesMultipleValuesMarker`,
  `automaticallyRearrangesObjects` (NO). Quasar's readings: objects are
  added at once (Apple defers `add:` to the run loop); the objects are
  arranged again after changes made through the controller, not after
  changes to their values; objects are compared by identity.
- (A11c) The controllers' bindings `contentObject` (an object
  controller), `contentArray` (an array controller) and `content`: the
  controller's content follows the model, and objects added or removed
  through the controller are set back on the model. The tables'
  bindings: `content` (a row per object of the bound array, usually
  `arrangedObjects`), `selectionIndexes` (both ways), and a column's
  `value` (`arrangedObjects.<key>`): the cell view's `objectValue`, and
  its text field's value (view-based tables; Quasar has no cell-based
  tables, and a nib's data cells are read, not used). `NSContentBinding`,
  `NSContentArrayBinding`, `NSContentObjectBinding`,
  `NSSelectionIndexesBinding`.
- The `predicate` binding of `NSSearchField` (A12c,
  `NSPredicateBinding`): `NSPredicateFormat` (`NSPredicateFormatBindingOption`)
  is required and must parse, else binding raises
  `NSInvalidArgumentException`; each search sets the model, through
  `setValue:forKeyPath:`, to the format's predicate with `$value` replaced by
  the search string, or to nil for an empty string. Only the view sets the
  model (the field's text is not set from it). `NSDisplayName`
  (`NSDisplayNameBindingOption`) is kept: it names the predicate in the
  search menu, which Quasar does not provide. `valueClassForBinding:`
  answers `NSPredicate`.
- Not done (planned): the controls as editors (`NSEditorRegistration`);
  `NSTreeController` and `NSDictionaryController`; the
  `contentArrayForMultipleSelection`, `contentValues`, `selectedObject`,
  `sortDescriptors` and `doubleClickTarget` bindings; the bindings of pop-up buttons and segmented
  controls; `textColor`, `font`;
  `optionDescriptionsForBinding:`; `NSUnarchiveFromData`,
  `NSSecureUnarchiveFromData`.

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
- `CoreText/CoreText.h`, with `CTFont.h`, `CTFontDescriptor.h`,
  `CTFontManager.h`, `CTStringAttributes.h`, `CTLine.h`, `CTRun.h`,
  `CTParagraphStyle.h`, `CTFrame.h` and `CTFramesetter.h`; and
  `CoreGraphics/CGFont.h` (`CGGlyph`) and `CoreFoundation/CFAttributedString.h`;
- `AppKit/AppKit.h`: `NSBeep` and, in Objective-C, `NSFont.h`,
  `NSFontDescriptor.h`, `NSParagraphStyle.h`, `NSGraphicsContext.h` and
  `NSStringDrawing.h`.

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
| `graphics/pango.nc` | Pango, HarfBuzz and GObject, opened with `dlopen` |
| `graphics/font.nc`, `line.nc`, `paragraph.nc`, `frame.nc`, `coretext.nc` | CoreText |
| `objc/cfattr.nc` | `CFAttributedString` over `NSAttributedString` |
| `cocoa/appkit.nc`, `cocoa/textkit.nc` | AppKit |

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
- `tests/appkit/run.sh` (`make appkit-test`) builds Objective-C programs
  with the SDK under ARC for macOS 10.13, 11 and 14 at -O2, for 11 at
  -O0 and with chained fixups. `text.m` (A3): `NSFont` (the standard
  sizes and fonts, weights, names, metrics equal to CoreText's, a missing
  name nil, toll-free bridging both ways), `NSFontDescriptor` (traits,
  families, added attributes), paragraph styles (defaults, setters,
  bridging to `CTParagraphStyle`, immutable copies raising), measuring
  (equal to CoreText's line, the default font, wrapped and one-line
  bounding rectangles, two lines), drawing without a context (a warning),
  into unflipped and flipped contexts (the point's meaning, upright
  text), in a rectangle (wrapped, centred, clipped), attributed strings
  with two colours, saving and restoring the current context, a
  non-bitmap context refused.
- `tests/appkit`'s `pasteboard.m` (A5): pasteboards by name and
  unique, change counts, types in order, strings as UTF-8, data, private
  types, removal, declaring and adding types, strings and URLs as
  objects, what is refused (numbers, a nil type), each pasteboard its
  own; without a window system.
- `tests/window/run.sh` (`make window-test`, A5) runs programs under a
  headless labwc (wlroots' headless backend, pixman, GTK's cairo
  renderer) and drives them through the compositor with `wtype` and
  `wlrctl`: the window listed with its title and app ID, a screen dump
  (`grim`) containing the offscreen snapshot of the same program
  (`find.py`), before and after a redraw without a resize; renaming,
  resizing from both sides (the top edge kept), maximizing, full screen
  and back (the frame restored), minimizing and restoring (the
  compositor's states checked with `wlrctl`), closing refused and then
  allowed, the last window ending the program; characters, function
  keys, modifiers, a dead key, a compose sequence, Command keys kept
  from the input method, a held key repeating, clicks, double clicks,
  buttons, scrolling, the cursor; Super as Command; copying between two
  Quasar programs, to `wl-paste` (with the MIME types offered) and from
  `wl-copy`; the appearance from the session's link. Negative: no display, no GTK, an
  unknown backend (status 5 and the message). Without labwc and the
  tools, the desktop checks are skipped and the skip is printed.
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
  - `text` (A3): fonts by Apple's names, host names and a missing name
    (the documented fallback), metrics, glyphs and advances, bold
    copies, the UI font sizes, descriptors; lines (widths equal to the
    font's advances, trailing white space, index and offset round trips,
    image bounds, flush offsets), runs (positions and UTF-16 indices,
    surrogate pairs, two fonts, a run's attributes), Hebrew and Arabic
    right to left (positions decreasing in string order, Arabic joined
    and ligated), combining marks; drawing (black by default, a coloured
    run, the context's colour, the text matrix and CTM, the ink inside
    the measured image bounds, a refused drawing mode, a NULL context);
    frames (word and character wrapping, a short box's visible range, a
    sub-range, right, centre and justified alignment, paragraph spacing
    and indents, a right-to-left paragraph, the suggested size, drawing
    inside the box, a non-path refused), paragraph style values and a
    wrong value size; and three expected images (Latin, Hebrew, Arabic at
    16 points) printed pixel by pixel. `text-nopango` runs with Pango
    hidden: fonts, lines and framesetters are NULL with the warning,
    paragraph styles still work.
  - Negative cases:
    - `CFRelease(NULL)` stops with the message and status 134;
    - a program importing `_CFMachPortGetTypeID` is refused (status 5), and
      `quasar deps` marks the import `MISSING`;
    - an Objective-C root class with a class method (`objc-class`) runs
      and exits 42 (the runtime's own tests are `tests/objc/runtime.sh`).
