/* Quasar SDK: NSStackView (docs/FRAMEWORKS.md §7g). Written for Quasar
 * from Apple's public documentation; not an Apple header. Gravity areas
 * other than the leading one (addView:inGravity: and the views
 * properties), the delegate, visibility priorities and clipping
 * resistance are not provided. */
#ifndef QUASAR_NSSTACKVIEW_H
#define QUASAR_NSSTACKVIEW_H

#include <AppKit/NSView.h>
#include <AppKit/NSLayoutConstraint.h>
#include <AppKit/NSUserInterfaceLayout.h>

typedef NS_ENUM(NSInteger, NSStackViewDistribution) {
    NSStackViewDistributionGravityAreas = -1,
    NSStackViewDistributionFill = 0,
    NSStackViewDistributionFillEqually = 1,
    NSStackViewDistributionFillProportionally = 2,
    NSStackViewDistributionEqualSpacing = 3,
    NSStackViewDistributionEqualCentering = 4
};

static const CGFloat NSStackViewSpacingUseDefault = 3.40282347e+38F;

@interface NSStackView : NSView
+ (instancetype)stackViewWithViews:(NSArray *)views;
@property (readonly, copy) NSArray *arrangedSubviews;
- (void)addArrangedSubview:(NSView *)view;
- (void)insertArrangedSubview:(NSView *)view atIndex:(NSInteger)index;
- (void)removeArrangedSubview:(NSView *)view;
@property NSUserInterfaceLayoutOrientation orientation;
@property NSLayoutAttribute alignment;
@property CGFloat spacing;
@property NSStackViewDistribution distribution;
@property NSEdgeInsets edgeInsets;
@property BOOL detachesHiddenViews;
- (NSLayoutPriority)huggingPriorityForOrientation:(NSLayoutConstraintOrientation)orientation;
- (void)setHuggingPriority:(NSLayoutPriority)priority forOrientation:(NSLayoutConstraintOrientation)orientation;
- (void)setCustomSpacing:(CGFloat)spacing afterView:(NSView *)view;
- (CGFloat)customSpacingAfterView:(NSView *)view;
@end

#endif
