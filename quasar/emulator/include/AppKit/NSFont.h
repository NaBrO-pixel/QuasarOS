/* Quasar SDK: NSFont (docs/FRAMEWORKS.md §7a), the class of CoreText's
 * CTFont objects: Apple's font names map to the host's fonts (AD-6).
 * fontWithName:size: is nil for a name that is neither one of Apple's nor
 * a host font. Weights above NSFontWeightMedium are bold. Written for
 * Quasar from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSFONT_H
#define QUASAR_NSFONT_H

#include <AppKit/NSFontDescriptor.h>

@class NSCoder;

@interface NSFont : NSObject
/* Decoding from a nib or a keyed archive (APPKIT.md A9c2, NIBS.md §9);
 * encoding is not implemented. */
- (instancetype)initWithCoder:(NSCoder *)coder;
+ (NSFont *)fontWithName:(NSString *)fontName size:(CGFloat)fontSize;
+ (NSFont *)fontWithDescriptor:(NSFontDescriptor *)fontDescriptor size:(CGFloat)fontSize;
+ (NSFont *)systemFontOfSize:(CGFloat)fontSize;
+ (NSFont *)boldSystemFontOfSize:(CGFloat)fontSize;
+ (NSFont *)systemFontOfSize:(CGFloat)fontSize weight:(NSFontWeight)weight;
+ (NSFont *)monospacedSystemFontOfSize:(CGFloat)fontSize weight:(NSFontWeight)weight;
+ (NSFont *)monospacedDigitSystemFontOfSize:(CGFloat)fontSize weight:(NSFontWeight)weight;
+ (NSFont *)userFontOfSize:(CGFloat)fontSize;
+ (NSFont *)userFixedPitchFontOfSize:(CGFloat)fontSize;
+ (NSFont *)labelFontOfSize:(CGFloat)fontSize;
+ (NSFont *)messageFontOfSize:(CGFloat)fontSize;
+ (NSFont *)menuFontOfSize:(CGFloat)fontSize;
+ (NSFont *)toolTipsFontOfSize:(CGFloat)fontSize;
+ (NSFont *)titleBarFontOfSize:(CGFloat)fontSize;
+ (NSFont *)controlContentFontOfSize:(CGFloat)fontSize;
+ (CGFloat)systemFontSize;
+ (CGFloat)smallSystemFontSize;
+ (CGFloat)labelFontSize;
@property(readonly) CGFloat pointSize;
@property(readonly, copy) NSString *fontName;
@property(readonly, copy) NSString *familyName;
@property(readonly, copy) NSString *displayName;
@property(readonly) CGFloat ascender;
@property(readonly) CGFloat descender; /* negative */
@property(readonly) CGFloat leading;
@property(readonly) CGFloat capHeight;
@property(readonly) CGFloat xHeight;
@property(readonly) CGFloat underlinePosition;
@property(readonly) CGFloat underlineThickness;
@property(readonly) CGFloat italicAngle;
@property(readonly, getter=isFixedPitch) BOOL fixedPitch;
@property(readonly, strong) NSFontDescriptor *fontDescriptor;
@end

#endif
