// quasar.corefoundation: NovaC bindings for Quasar's CoreFoundation subset
// (docs/FRAMEWORKS.md §2-§4, docs/SDK.md §4). The declarations follow the
// C headers in include/CoreFoundation/ one for one. Calling them needs an
// `unsafe` block, as for any C function: CF objects are reference counted
// by hand (CFRetain/CFRelease), and NovaC's borrow checker does not see
// them. Opaque CF types are pointers to opaque structs; pass any of them
// where a CFTypeRef is expected with `corefoundation.ref(x)`.
@mode(controlled) module quasar.corefoundation;

public struct CFAllocator;
public struct CFString;
public struct CFArray;
public struct CFDictionary;
public struct CFNumber;
public struct CFBoolean;
public struct CFNull;
public struct CFData;
public struct CFAttributedString;

public typedef c_void* CFTypeRef;
public typedef CFAllocator* CFAllocatorRef;
public typedef CFString* CFStringRef;
public typedef CFString* CFMutableStringRef;
public typedef CFArray* CFArrayRef;
public typedef CFArray* CFMutableArrayRef;
public typedef CFDictionary* CFDictionaryRef;
public typedef CFDictionary* CFMutableDictionaryRef;
public typedef CFNumber* CFNumberRef;
public typedef CFBoolean* CFBooleanRef;
public typedef CFNull* CFNullRef;
public typedef CFData* CFDataRef;
public typedef CFData* CFMutableDataRef;
public typedef CFAttributedString* CFAttributedStringRef;
public typedef CFAttributedString* CFMutableAttributedStringRef;

public typedef i64 CFIndex;
public typedef u64 CFTypeID;
public typedef u64 CFOptionFlags;
public typedef u64 CFHashCode;
public typedef u8 Boolean;
public typedef u16 UniChar;
public typedef u32 CFStringEncoding;
public typedef i64 CFNumberType;
public typedef i64 CFComparisonResult;
public typedef f64 CFAbsoluteTime;

@repr(C) public struct CFRange {
    public CFIndex location;
    public CFIndex length;
}
public CFRange CFRangeMake(CFIndex location, CFIndex length) { return CFRange{.location = location, .length = length}; }

public constexpr CFIndex kCFNotFound = -1;
public constexpr CFComparisonResult kCFCompareLessThan = -1;
public constexpr CFComparisonResult kCFCompareEqualTo = 0;
public constexpr CFComparisonResult kCFCompareGreaterThan = 1;

// The encodings Quasar supports (FRAMEWORKS.md §3).
public constexpr CFStringEncoding kCFStringEncodingMacRoman = 0;
public constexpr CFStringEncoding kCFStringEncodingISOLatin1 = 0x0201;
public constexpr CFStringEncoding kCFStringEncodingASCII = 0x0600;
public constexpr CFStringEncoding kCFStringEncodingUnicode = 0x0100;
public constexpr CFStringEncoding kCFStringEncodingUTF8 = 0x08000100;
public constexpr CFStringEncoding kCFStringEncodingUTF16 = 0x0100;
public constexpr CFStringEncoding kCFStringEncodingUTF16BE = 0x10000100;
public constexpr CFStringEncoding kCFStringEncodingUTF16LE = 0x14000100;

public constexpr CFOptionFlags kCFCompareCaseInsensitive = 1;
public constexpr CFOptionFlags kCFCompareBackwards = 4;
public constexpr CFOptionFlags kCFCompareAnchored = 8;

public constexpr CFNumberType kCFNumberSInt8Type = 1;
public constexpr CFNumberType kCFNumberSInt16Type = 2;
public constexpr CFNumberType kCFNumberSInt32Type = 3;
public constexpr CFNumberType kCFNumberSInt64Type = 4;
public constexpr CFNumberType kCFNumberFloat32Type = 5;
public constexpr CFNumberType kCFNumberFloat64Type = 6;
public constexpr CFNumberType kCFNumberCharType = 7;
public constexpr CFNumberType kCFNumberShortType = 8;
public constexpr CFNumberType kCFNumberIntType = 9;
public constexpr CFNumberType kCFNumberLongType = 10;
public constexpr CFNumberType kCFNumberLongLongType = 11;
public constexpr CFNumberType kCFNumberFloatType = 12;
public constexpr CFNumberType kCFNumberDoubleType = 13;
public constexpr CFNumberType kCFNumberCFIndexType = 14;
public constexpr CFNumberType kCFNumberNSIntegerType = 15;
public constexpr CFNumberType kCFNumberCGFloatType = 16;

// The callback tables (function pointers as opaque addresses).
@repr(C) public struct CFArrayCallBacks {
    public CFIndex version;
    public c_void* retain;
    public c_void* release;
    public c_void* copyDescription;
    public c_void* equal;
}
@repr(C) public struct CFDictionaryKeyCallBacks {
    public CFIndex version;
    public c_void* retain;
    public c_void* release;
    public c_void* copyDescription;
    public c_void* equal;
    public c_void* hash;
}
@repr(C) public struct CFDictionaryValueCallBacks {
    public CFIndex version;
    public c_void* retain;
    public c_void* release;
    public c_void* copyDescription;
    public c_void* equal;
}

// A comparator for CFArraySortValues, and the appliers.
public typedef @callconv(c) CFComparisonResult fn(const c_void*, const c_void*, c_void*) CFComparatorFunction;
public typedef @callconv(c) void fn(const c_void*, c_void*) CFArrayApplierFunction;
public typedef @callconv(c) void fn(const c_void*, const c_void*, c_void*) CFDictionaryApplierFunction;

extern "C" {
    public static CFAllocatorRef kCFAllocatorDefault;
    public static CFAllocatorRef kCFAllocatorSystemDefault;
    public static CFAllocatorRef kCFAllocatorMalloc;
    public static CFAllocatorRef kCFAllocatorNull;
    public static CFBooleanRef kCFBooleanTrue;
    public static CFBooleanRef kCFBooleanFalse;
    public static CFNullRef kCFNull;
    public static CFArrayCallBacks kCFTypeArrayCallBacks;
    public static CFDictionaryKeyCallBacks kCFTypeDictionaryKeyCallBacks;
    public static CFDictionaryKeyCallBacks kCFCopyStringDictionaryKeyCallBacks;
    public static CFDictionaryValueCallBacks kCFTypeDictionaryValueCallBacks;
    public static f64 kCFAbsoluteTimeIntervalSince1970;
    public static f64 kCFAbsoluteTimeIntervalSince1904;

    // Base
    public CFTypeRef CFRetain(CFTypeRef cf);
    public void CFRelease(CFTypeRef cf);
    public CFIndex CFGetRetainCount(CFTypeRef cf);
    public CFTypeID CFGetTypeID(CFTypeRef cf);
    public Boolean CFEqual(CFTypeRef a, CFTypeRef b);
    public CFHashCode CFHash(CFTypeRef cf);
    public CFStringRef CFCopyDescription(CFTypeRef cf);
    public CFStringRef CFCopyTypeIDDescription(CFTypeID type_id);
    public CFAllocatorRef CFGetAllocator(CFTypeRef cf);
    public void CFShow(CFTypeRef cf);
    public CFTypeID CFAllocatorGetTypeID();
    public CFAllocatorRef CFAllocatorGetDefault();
    public c_void* CFAllocatorAllocate(CFAllocatorRef allocator, CFIndex size, CFOptionFlags hint);
    public c_void* CFAllocatorReallocate(CFAllocatorRef allocator, c_void* p, CFIndex size, CFOptionFlags hint);
    public void CFAllocatorDeallocate(CFAllocatorRef allocator, c_void* p);
    public CFAbsoluteTime CFAbsoluteTimeGetCurrent();
    public CFTypeID CFNullGetTypeID();

    // CFString
    public CFStringRef __CFStringMakeConstantString(const c_char* s);
    public CFTypeID CFStringGetTypeID();
    public CFStringRef CFStringCreateWithCString(CFAllocatorRef alloc, const c_char* s, CFStringEncoding encoding);
    public CFStringRef CFStringCreateWithBytes(CFAllocatorRef alloc, const u8* bytes, CFIndex n, CFStringEncoding encoding, Boolean external);
    public CFStringRef CFStringCreateWithCharacters(CFAllocatorRef alloc, const UniChar* chars, CFIndex n);
    public CFStringRef CFStringCreateCopy(CFAllocatorRef alloc, CFStringRef s);
    public CFStringRef CFStringCreateWithSubstring(CFAllocatorRef alloc, CFStringRef s, CFRange range);
    public CFStringRef CFStringCreateWithFormat(CFAllocatorRef alloc, CFTypeRef options, CFStringRef format, ...);
    public CFMutableStringRef CFStringCreateMutable(CFAllocatorRef alloc, CFIndex max_length);
    public CFMutableStringRef CFStringCreateMutableCopy(CFAllocatorRef alloc, CFIndex max_length, CFStringRef s);
    public CFIndex CFStringGetLength(CFStringRef s);
    public UniChar CFStringGetCharacterAtIndex(CFStringRef s, CFIndex i);
    public void CFStringGetCharacters(CFStringRef s, CFRange range, UniChar* buffer);
    public Boolean CFStringGetCString(CFStringRef s, c_char* buffer, CFIndex size, CFStringEncoding encoding);
    public const c_char* CFStringGetCStringPtr(CFStringRef s, CFStringEncoding encoding);
    public CFIndex CFStringGetMaximumSizeForEncoding(CFIndex length, CFStringEncoding encoding);
    public CFStringEncoding CFStringGetSystemEncoding();
    public Boolean CFStringIsEncodingAvailable(CFStringEncoding encoding);
    public i32 CFStringGetIntValue(CFStringRef s);
    public f64 CFStringGetDoubleValue(CFStringRef s);
    public CFComparisonResult CFStringCompare(CFStringRef a, CFStringRef b, CFOptionFlags options);
    public Boolean CFStringHasPrefix(CFStringRef s, CFStringRef prefix);
    public Boolean CFStringHasSuffix(CFStringRef s, CFStringRef suffix);
    public CFRange CFStringFind(CFStringRef s, CFStringRef find, CFOptionFlags options);
    public CFArrayRef CFStringCreateArrayBySeparatingStrings(CFAllocatorRef alloc, CFStringRef s, CFStringRef separator);
    public CFStringRef CFStringCreateByCombiningStrings(CFAllocatorRef alloc, CFArrayRef a, CFStringRef separator);
    public void CFStringAppend(CFMutableStringRef s, CFStringRef appended);
    public void CFStringAppendCString(CFMutableStringRef s, const c_char* c, CFStringEncoding encoding);
    public void CFStringAppendCharacters(CFMutableStringRef s, const UniChar* chars, CFIndex n);
    public void CFStringAppendFormat(CFMutableStringRef s, CFTypeRef options, CFStringRef format, ...);
    public void CFStringInsert(CFMutableStringRef s, CFIndex i, CFStringRef inserted);
    public void CFStringDelete(CFMutableStringRef s, CFRange range);
    public void CFStringReplaceAll(CFMutableStringRef s, CFStringRef replacement);
    public void CFStringUppercase(CFMutableStringRef s, const c_void* locale);
    public void CFStringLowercase(CFMutableStringRef s, const c_void* locale);

    // CFNumber, CFBoolean
    public CFTypeID CFNumberGetTypeID();
    public CFNumberRef CFNumberCreate(CFAllocatorRef alloc, CFNumberType type, const c_void* value);
    public CFNumberType CFNumberGetType(CFNumberRef n);
    public CFIndex CFNumberGetByteSize(CFNumberRef n);
    public Boolean CFNumberIsFloatType(CFNumberRef n);
    public Boolean CFNumberGetValue(CFNumberRef n, CFNumberType type, c_void* value);
    public CFComparisonResult CFNumberCompare(CFNumberRef a, CFNumberRef b, c_void* context);
    public CFTypeID CFBooleanGetTypeID();
    public Boolean CFBooleanGetValue(CFBooleanRef b);

    // CFData
    public CFTypeID CFDataGetTypeID();
    public CFDataRef CFDataCreate(CFAllocatorRef alloc, const u8* bytes, CFIndex length);
    public CFDataRef CFDataCreateCopy(CFAllocatorRef alloc, CFDataRef d);
    public CFMutableDataRef CFDataCreateMutable(CFAllocatorRef alloc, CFIndex capacity);
    public CFMutableDataRef CFDataCreateMutableCopy(CFAllocatorRef alloc, CFIndex capacity, CFDataRef d);
    public CFIndex CFDataGetLength(CFDataRef d);
    public const u8* CFDataGetBytePtr(CFDataRef d);
    public u8* CFDataGetMutableBytePtr(CFMutableDataRef d);
    public void CFDataGetBytes(CFDataRef d, CFRange range, u8* buffer);
    public void CFDataAppendBytes(CFMutableDataRef d, const u8* bytes, CFIndex length);
    public void CFDataSetLength(CFMutableDataRef d, CFIndex length);
    public void CFDataIncreaseLength(CFMutableDataRef d, CFIndex extra);

    // CFArray
    public CFTypeID CFArrayGetTypeID();
    public CFArrayRef CFArrayCreate(CFAllocatorRef alloc, const c_void** values, CFIndex n, const CFArrayCallBacks* callbacks);
    public CFArrayRef CFArrayCreateCopy(CFAllocatorRef alloc, CFArrayRef a);
    public CFMutableArrayRef CFArrayCreateMutable(CFAllocatorRef alloc, CFIndex capacity, const CFArrayCallBacks* callbacks);
    public CFMutableArrayRef CFArrayCreateMutableCopy(CFAllocatorRef alloc, CFIndex capacity, CFArrayRef a);
    public CFIndex CFArrayGetCount(CFArrayRef a);
    public const c_void* CFArrayGetValueAtIndex(CFArrayRef a, CFIndex i);
    public void CFArrayGetValues(CFArrayRef a, CFRange range, const c_void** values);
    public Boolean CFArrayContainsValue(CFArrayRef a, CFRange range, const c_void* value);
    public CFIndex CFArrayGetFirstIndexOfValue(CFArrayRef a, CFRange range, const c_void* value);
    public CFIndex CFArrayGetLastIndexOfValue(CFArrayRef a, CFRange range, const c_void* value);
    public CFIndex CFArrayGetCountOfValue(CFArrayRef a, CFRange range, const c_void* value);
    public void CFArrayApplyFunction(CFArrayRef a, CFRange range, CFArrayApplierFunction applier, c_void* context);
    public void CFArrayAppendValue(CFMutableArrayRef a, const c_void* value);
    public void CFArrayInsertValueAtIndex(CFMutableArrayRef a, CFIndex i, const c_void* value);
    public void CFArraySetValueAtIndex(CFMutableArrayRef a, CFIndex i, const c_void* value);
    public void CFArrayRemoveValueAtIndex(CFMutableArrayRef a, CFIndex i);
    public void CFArrayRemoveAllValues(CFMutableArrayRef a);
    public void CFArrayExchangeValuesAtIndices(CFMutableArrayRef a, CFIndex i, CFIndex j);
    public void CFArrayAppendArray(CFMutableArrayRef a, CFArrayRef other, CFRange range);
    public void CFArraySortValues(CFMutableArrayRef a, CFRange range, CFComparatorFunction comparator, c_void* context);

    // CFDictionary
    public CFTypeID CFDictionaryGetTypeID();
    public CFDictionaryRef CFDictionaryCreate(CFAllocatorRef alloc, const c_void** keys, const c_void** values, CFIndex n,
                                              const CFDictionaryKeyCallBacks* kcb, const CFDictionaryValueCallBacks* vcb);
    public CFDictionaryRef CFDictionaryCreateCopy(CFAllocatorRef alloc, CFDictionaryRef d);
    public CFMutableDictionaryRef CFDictionaryCreateMutable(CFAllocatorRef alloc, CFIndex capacity,
                                                            const CFDictionaryKeyCallBacks* kcb, const CFDictionaryValueCallBacks* vcb);
    public CFMutableDictionaryRef CFDictionaryCreateMutableCopy(CFAllocatorRef alloc, CFIndex capacity, CFDictionaryRef d);
    public CFIndex CFDictionaryGetCount(CFDictionaryRef d);
    public const c_void* CFDictionaryGetValue(CFDictionaryRef d, const c_void* key);
    public Boolean CFDictionaryGetValueIfPresent(CFDictionaryRef d, const c_void* key, const c_void** value);
    public Boolean CFDictionaryContainsKey(CFDictionaryRef d, const c_void* key);
    public Boolean CFDictionaryContainsValue(CFDictionaryRef d, const c_void* value);
    public void CFDictionaryGetKeysAndValues(CFDictionaryRef d, const c_void** keys, const c_void** values);
    public void CFDictionaryApplyFunction(CFDictionaryRef d, CFDictionaryApplierFunction applier, c_void* context);
    public void CFDictionaryAddValue(CFMutableDictionaryRef d, const c_void* key, const c_void* value);
    public void CFDictionarySetValue(CFMutableDictionaryRef d, const c_void* key, const c_void* value);
    public void CFDictionaryReplaceValue(CFMutableDictionaryRef d, const c_void* key, const c_void* value);
    public void CFDictionaryRemoveValue(CFMutableDictionaryRef d, const c_void* key);
    public void CFDictionaryRemoveAllValues(CFMutableDictionaryRef d);
    // CFAttributedString (FRAMEWORKS.md §3), bridged with NSAttributedString.
    public CFAttributedStringRef CFAttributedStringCreate(CFAllocatorRef alloc, CFStringRef s, CFDictionaryRef attributes);
    public CFAttributedStringRef CFAttributedStringCreateWithSubstring(CFAllocatorRef alloc, CFAttributedStringRef a, CFRange range);
    public CFAttributedStringRef CFAttributedStringCreateCopy(CFAllocatorRef alloc, CFAttributedStringRef a);
    public CFMutableAttributedStringRef CFAttributedStringCreateMutable(CFAllocatorRef alloc, CFIndex max_length);
    public CFMutableAttributedStringRef CFAttributedStringCreateMutableCopy(CFAllocatorRef alloc, CFIndex max_length, CFAttributedStringRef a);
    public CFStringRef CFAttributedStringGetString(CFAttributedStringRef a);
    public CFIndex CFAttributedStringGetLength(CFAttributedStringRef a);
    public CFDictionaryRef CFAttributedStringGetAttributes(CFAttributedStringRef a, CFIndex loc, CFRange* effective);
    public CFTypeRef CFAttributedStringGetAttribute(CFAttributedStringRef a, CFIndex loc, CFStringRef name, CFRange* effective);
    public CFDictionaryRef CFAttributedStringGetAttributesAndLongestEffectiveRange(CFAttributedStringRef a, CFIndex loc, CFRange within, CFRange* longest);
    public void CFAttributedStringReplaceString(CFMutableAttributedStringRef a, CFRange range, CFStringRef replacement);
    public void CFAttributedStringReplaceAttributedString(CFMutableAttributedStringRef a, CFRange range, CFAttributedStringRef replacement);
    public void CFAttributedStringSetAttributes(CFMutableAttributedStringRef a, CFRange range, CFDictionaryRef replacement, Boolean clear);
    public void CFAttributedStringSetAttribute(CFMutableAttributedStringRef a, CFRange range, CFStringRef name, CFTypeRef value);
    public void CFAttributedStringRemoveAttribute(CFMutableAttributedStringRef a, CFRange range, CFStringRef name);
    public void CFAttributedStringBeginEditing(CFMutableAttributedStringRef a);
    public void CFAttributedStringEndEditing(CFMutableAttributedStringRef a);
}

// Any CF object (or other pointer) as a CFTypeRef or `const void *` value.
public CFTypeRef ref<T>(T* p) { return ptr_cast::<c_void*>(p); }
public const c_void* value<T>(T* p) { return ptr_cast::<const c_void*>(p); }

// CFSTR("...") for NovaC: an immortal, uniqued constant string. Pass a C
// string literal (c"...").
public CFStringRef CFSTR(const c_char* s) {
    unsafe { return __CFStringMakeConstantString(s); }
}
