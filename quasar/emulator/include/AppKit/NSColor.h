/* Quasar SDK: NSColor (docs/FRAMEWORKS.md §7b). System colours are
 * QuasarOS's palette, resolved for the current appearance; the component
 * accessors raise for colours of another kind, as on macOS.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. Declares only what Quasar implements. */
#ifndef QUASAR_NSCOLOR_H
#define QUASAR_NSCOLOR_H

#include <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <AppKit/NSColorSpace.h>

typedef NSString *NSColorSpaceName;
extern NSColorSpaceName const NSCalibratedRGBColorSpace;
extern NSColorSpaceName const NSDeviceRGBColorSpace;
extern NSColorSpaceName const NSCalibratedWhiteColorSpace;
extern NSColorSpaceName const NSDeviceWhiteColorSpace;

typedef enum {
    NSColorTypeComponentBased = 0,
    NSColorTypePattern = 1,
    NSColorTypeCatalog = 2
} NSColorType;

@interface NSColor : NSObject
/* Decoding from a nib or a keyed archive (APPKIT.md A9c2, NIBS.md §9);
 * encoding is not implemented. */
- (instancetype)initWithCoder:(NSCoder *)coder;
+ (NSColor *)colorWithRed:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha;
+ (NSColor *)colorWithSRGBRed:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha;
+ (NSColor *)colorWithCalibratedRed:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha;
+ (NSColor *)colorWithDeviceRed:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha;
+ (NSColor *)colorWithDisplayP3Red:(CGFloat)red green:(CGFloat)green blue:(CGFloat)blue alpha:(CGFloat)alpha;
+ (NSColor *)colorWithHue:(CGFloat)hue saturation:(CGFloat)saturation brightness:(CGFloat)brightness alpha:(CGFloat)alpha;
+ (NSColor *)colorWithCalibratedHue:(CGFloat)hue saturation:(CGFloat)saturation brightness:(CGFloat)brightness alpha:(CGFloat)alpha;
+ (NSColor *)colorWithDeviceHue:(CGFloat)hue saturation:(CGFloat)saturation brightness:(CGFloat)brightness alpha:(CGFloat)alpha;
+ (NSColor *)colorWithWhite:(CGFloat)white alpha:(CGFloat)alpha;
+ (NSColor *)colorWithCalibratedWhite:(CGFloat)white alpha:(CGFloat)alpha;
+ (NSColor *)colorWithDeviceWhite:(CGFloat)white alpha:(CGFloat)alpha;
+ (NSColor *)colorWithGenericGamma22White:(CGFloat)white alpha:(CGFloat)alpha;
+ (NSColor *)colorWithCGColor:(CGColorRef)cgColor;
/* nil: there are no asset catalogs. */
+ (NSColor *)colorNamed:(NSString *)name;
+ (NSColor *)colorNamed:(NSString *)name bundle:(NSBundle *)bundle;

@property(class, readonly) NSColor *blackColor;
@property(class, readonly) NSColor *whiteColor;
@property(class, readonly) NSColor *grayColor;
@property(class, readonly) NSColor *lightGrayColor;
@property(class, readonly) NSColor *darkGrayColor;
@property(class, readonly) NSColor *clearColor;
@property(class, readonly) NSColor *redColor;
@property(class, readonly) NSColor *greenColor;
@property(class, readonly) NSColor *blueColor;
@property(class, readonly) NSColor *cyanColor;
@property(class, readonly) NSColor *yellowColor;
@property(class, readonly) NSColor *magentaColor;
@property(class, readonly) NSColor *orangeColor;
@property(class, readonly) NSColor *purpleColor;
@property(class, readonly) NSColor *brownColor;

@property(class, readonly) NSColor *labelColor;
@property(class, readonly) NSColor *secondaryLabelColor;
@property(class, readonly) NSColor *tertiaryLabelColor;
@property(class, readonly) NSColor *quaternaryLabelColor;
@property(class, readonly) NSColor *textColor;
@property(class, readonly) NSColor *placeholderTextColor;
@property(class, readonly) NSColor *selectedTextColor;
@property(class, readonly) NSColor *textBackgroundColor;
@property(class, readonly) NSColor *selectedTextBackgroundColor;
@property(class, readonly) NSColor *windowBackgroundColor;
@property(class, readonly) NSColor *underPageBackgroundColor;
@property(class, readonly) NSColor *controlBackgroundColor;
@property(class, readonly) NSColor *controlColor;
@property(class, readonly) NSColor *controlTextColor;
@property(class, readonly) NSColor *disabledControlTextColor;
@property(class, readonly) NSColor *selectedControlColor;
@property(class, readonly) NSColor *selectedControlTextColor;
@property(class, readonly) NSColor *alternateSelectedControlTextColor;
@property(class, readonly) NSColor *separatorColor;
@property(class, readonly) NSColor *gridColor;
@property(class, readonly) NSColor *controlAccentColor;
@property(class, readonly) NSColor *keyboardFocusIndicatorColor;
@property(class, readonly) NSColor *linkColor;
@property(class, readonly) NSColor *selectedContentBackgroundColor;
@property(class, readonly) NSColor *unemphasizedSelectedContentBackgroundColor;
@property(class, readonly) NSColor *windowFrameTextColor;
@property(class, readonly) NSColor *headerTextColor;
@property(class, readonly) NSColor *systemRedColor;
@property(class, readonly) NSColor *systemBlueColor;
@property(class, readonly) NSColor *systemOrangeColor;
@property(class, readonly) NSColor *systemYellowColor;
@property(class, readonly) NSColor *systemGreenColor;
@property(class, readonly) NSColor *systemPurpleColor;
@property(class, readonly) NSColor *systemPinkColor;
@property(class, readonly) NSColor *systemGrayColor;
@property(class, readonly) NSColor *systemTealColor;
@property(class, readonly) NSColor *systemBrownColor;
@property(class, readonly) NSColor *shadowColor;
@property(class, readonly) NSColor *highlightColor;

@property(readonly) NSColorType type;
@property(readonly) CGFloat redComponent;
@property(readonly) CGFloat greenComponent;
@property(readonly) CGFloat blueComponent;
@property(readonly) CGFloat whiteComponent;
@property(readonly) CGFloat alphaComponent;
@property(readonly) CGFloat hueComponent;
@property(readonly) CGFloat saturationComponent;
@property(readonly) CGFloat brightnessComponent;
- (void)getRed:(CGFloat *)red green:(CGFloat *)green blue:(CGFloat *)blue alpha:(CGFloat *)alpha;
- (void)getHue:(CGFloat *)hue saturation:(CGFloat *)saturation brightness:(CGFloat *)brightness alpha:(CGFloat *)alpha;
- (void)getWhite:(CGFloat *)white alpha:(CGFloat *)alpha;
@property(readonly) CGColorRef CGColor;
- (NSColor *)colorWithAlphaComponent:(CGFloat)alpha;
- (NSColor *)blendedColorWithFraction:(CGFloat)fraction ofColor:(NSColor *)color;
- (NSColor *)highlightWithLevel:(CGFloat)val;
- (NSColor *)shadowWithLevel:(CGFloat)val;
- (NSColor *)colorUsingColorSpace:(NSColorSpace *)space;
- (NSColor *)colorUsingColorSpaceName:(NSColorSpaceName)name;
@property(readonly, copy) NSColorSpaceName colorSpaceName;
@property(readonly) NSColorSpace *colorSpace;
@property(readonly) NSInteger numberOfComponents;
- (void)set;
- (void)setFill;
- (void)setStroke;
@end

#endif
