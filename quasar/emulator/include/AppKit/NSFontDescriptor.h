/* Quasar SDK: NSFontDescriptor (docs/FRAMEWORKS.md §7a), the class of
 * CoreText's CTFontDescriptor objects. Written for Quasar from Apple's
 * public documentation; not an Apple header. */
#ifndef QUASAR_NSFONTDESCRIPTOR_H
#define QUASAR_NSFONTDESCRIPTOR_H

#include <Foundation/Foundation.h>
#include <CoreText/CoreText.h>

typedef NSString *NSFontDescriptorAttributeName;
typedef NSString *NSFontDescriptorTraitKey;
typedef UInt32 NSFontDescriptorSymbolicTraits;
enum {
    NSFontDescriptorTraitItalic = 1u << 0,
    NSFontDescriptorTraitBold = 1u << 1,
    NSFontDescriptorTraitMonoSpace = 1u << 10
};
typedef double NSFontWeight;

extern NSFontDescriptorAttributeName const NSFontNameAttribute;
extern NSFontDescriptorAttributeName const NSFontFamilyAttribute;
extern NSFontDescriptorAttributeName const NSFontSizeAttribute;
extern NSFontDescriptorAttributeName const NSFontTraitsAttribute;
extern NSFontDescriptorAttributeName const NSFontFaceAttribute;
extern NSFontDescriptorTraitKey const NSFontSymbolicTrait;
extern NSFontDescriptorTraitKey const NSFontWeightTrait;
extern const NSFontWeight NSFontWeightUltraLight, NSFontWeightThin, NSFontWeightLight, NSFontWeightRegular, NSFontWeightMedium,
    NSFontWeightSemibold, NSFontWeightBold, NSFontWeightHeavy, NSFontWeightBlack;

@interface NSFontDescriptor : NSObject
+ (NSFontDescriptor *)fontDescriptorWithName:(NSString *)name size:(CGFloat)size;
+ (NSFontDescriptor *)fontDescriptorWithFontAttributes:(NSDictionary *)attributes;
@property(readonly, copy) NSDictionary *fontAttributes;
@property(readonly, copy) NSString *postscriptName;
@property(readonly) CGFloat pointSize;
/* Bold, italic and monospace; the traits replace the descriptor's. */
@property(readonly) NSFontDescriptorSymbolicTraits symbolicTraits;
- (id)objectForKey:(NSFontDescriptorAttributeName)attribute;
- (NSFontDescriptor *)fontDescriptorWithSymbolicTraits:(NSFontDescriptorSymbolicTraits)symbolicTraits;
- (NSFontDescriptor *)fontDescriptorWithFamily:(NSString *)newFamily;
- (NSFontDescriptor *)fontDescriptorByAddingAttributes:(NSDictionary *)attributes;
@end

#endif
