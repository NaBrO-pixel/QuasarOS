/* Quasar SDK: NSViewController (docs/FRAMEWORKS.md §7g). Written for
 * Quasar from Apple's public documentation; not an Apple header. Nibs and
 * storyboards are not provided (AD-11): override loadView or set the view.
 * Presentations, segues and the layout callbacks are not provided. */
#ifndef QUASAR_NSVIEWCONTROLLER_H
#define QUASAR_NSVIEWCONTROLLER_H

#include <AppKit/NSResponder.h>
#include <AppKit/NSView.h>
#include <AppKit/NSWindow.h>

@interface NSViewController : NSResponder
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil;
@property (strong) NSView *view;
- (void)loadView;
@property (readonly, getter=isViewLoaded) BOOL viewLoaded;
- (void)viewDidLoad;
- (void)viewWillAppear;
- (void)viewDidAppear;
- (void)viewWillDisappear;
- (void)viewDidDisappear;
@property (nullable, copy) NSString *title;
@property (nullable, strong) id representedObject;
@property (nullable, readonly, copy) NSString *nibName;
@property (nullable, readonly, strong) NSBundle *nibBundle;
@property NSSize preferredContentSize;
@property (readonly, copy) NSArray *childViewControllers;
@property (nullable, readonly) NSViewController *parentViewController;
- (void)addChildViewController:(NSViewController *)childViewController;
- (void)insertChildViewController:(NSViewController *)childViewController atIndex:(NSInteger)index;
- (void)removeChildViewControllerAtIndex:(NSInteger)index;
- (void)removeFromParentViewController;
@end

@interface NSWindow (NSViewController)
+ (instancetype)windowWithContentViewController:(NSViewController *)contentViewController;
@property (nullable, strong) NSViewController *contentViewController;
@end

#endif
