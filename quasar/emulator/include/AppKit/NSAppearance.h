/* Quasar SDK: NSAppearance (docs/FRAMEWORKS.md §7b): light (Aqua) and
 * dark (DarkAqua); light unless QUASAR_APPEARANCE=dark.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. Declares only what Quasar implements. */
#ifndef QUASAR_NSAPPEARANCE_H
#define QUASAR_NSAPPEARANCE_H

#include <Foundation/Foundation.h>

typedef NSString *NSAppearanceName;
extern NSAppearanceName const NSAppearanceNameAqua;
extern NSAppearanceName const NSAppearanceNameDarkAqua;
extern NSAppearanceName const NSAppearanceNameVibrantLight;
extern NSAppearanceName const NSAppearanceNameVibrantDark;

@interface NSAppearance : NSObject
+ (NSAppearance *)appearanceNamed:(NSAppearanceName)name;
@property(class, readonly) NSAppearance *currentDrawingAppearance;
+ (NSAppearance *)currentAppearance;
+ (void)setCurrentAppearance:(NSAppearance *)appearance;
@property(readonly, copy) NSAppearanceName name;
- (NSAppearanceName)bestMatchFromAppearancesWithNames:(NSArray *)appearances;
- (void)performAsCurrentDrawingAppearance:(void (^)(void))block;
@end

#endif
