/* Quasar SDK: font descriptors (docs/FRAMEWORKS.md §6b). A descriptor
 * holds its attributes; a font is made from its family (or name), size
 * and bold and italic traits. */
#ifndef QUASAR_CTFONTDESCRIPTOR_H
#define QUASAR_CTFONTDESCRIPTOR_H

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>

CF_EXTERN_C_BEGIN

typedef const struct __CTFontDescriptor *CTFontDescriptorRef;

typedef UInt32 CTFontSymbolicTraits;
enum {
    kCTFontTraitItalic = 1u << 0,
    kCTFontTraitBold = 1u << 1,
    kCTFontTraitMonoSpace = 1u << 10,
    kCTFontItalicTrait = kCTFontTraitItalic,
    kCTFontBoldTrait = kCTFontTraitBold,
    kCTFontMonoSpaceTrait = kCTFontTraitMonoSpace,
    kCTFontTraitClassMask = 15u << 28
};

extern const CFStringRef kCTFontNameAttribute;
extern const CFStringRef kCTFontFamilyNameAttribute;
extern const CFStringRef kCTFontStyleNameAttribute;
extern const CFStringRef kCTFontSizeAttribute;
extern const CFStringRef kCTFontTraitsAttribute;
extern const CFStringRef kCTFontSymbolicTrait;
extern const CFStringRef kCTFontWeightTrait;

CFTypeID CTFontDescriptorGetTypeID(void);
CTFontDescriptorRef CTFontDescriptorCreateWithNameAndSize(CFStringRef name, CGFloat size);
CTFontDescriptorRef CTFontDescriptorCreateWithAttributes(CFDictionaryRef attributes);
CTFontDescriptorRef CTFontDescriptorCreateCopyWithAttributes(CTFontDescriptorRef original, CFDictionaryRef attributes);
CTFontDescriptorRef CTFontDescriptorCreateCopyWithFamily(CTFontDescriptorRef original, CFStringRef family);
CTFontDescriptorRef CTFontDescriptorCreateCopyWithSymbolicTraits(CTFontDescriptorRef original, CTFontSymbolicTraits symTraitValue,
                                                                 CTFontSymbolicTraits symTraitMask);
CFDictionaryRef CTFontDescriptorCopyAttributes(CTFontDescriptorRef descriptor);
CFTypeRef CTFontDescriptorCopyAttribute(CTFontDescriptorRef descriptor, CFStringRef attribute);

CF_EXTERN_C_END

#endif
