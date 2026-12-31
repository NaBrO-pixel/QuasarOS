/* Quasar SDK: NSUserNotification and NSUserNotificationCenter
 * (docs/REAL_APPLICATIONS.md RD-10). Written for Quasar from Apple's
 * public documentation of Foundation; not an Apple header. Quasar shows no
 * desktop notification yet (planned): delivering one writes
 * "NSUserNotification: TITLE: TEXT" to the log, keeps it among the
 * delivered notifications and tells the delegate. No sound is played. */
#ifndef QUASAR_NSUSERNOTIFICATION_H
#define QUASAR_NSUSERNOTIFICATION_H

#include <Foundation/NSObjCRuntime.h>

@class NSString, NSDictionary, NSDate, NSArray;

/* Its value is its own name (Apple does not document the value). */
extern NSString * const NSUserNotificationDefaultSoundName;

@interface NSUserNotification : NSObject
@property (copy) NSString *title;
@property (copy) NSString *subtitle;
@property (copy) NSString *informativeText;
@property (copy) NSString *soundName;
@property (copy) NSString *identifier;
@property (copy) NSDictionary *userInfo;
@property (readonly, copy) NSDate *deliveryDate;
@property (readonly, copy) NSDate *actualDeliveryDate;
@property (readonly, getter=isPresented) BOOL presented;
@end

@class NSUserNotificationCenter;

@protocol NSUserNotificationCenterDelegate <NSObject>
@optional
- (void)userNotificationCenter:(NSUserNotificationCenter *)center didDeliverNotification:(NSUserNotification *)notification;
@end

@interface NSUserNotificationCenter : NSObject
@property (class, readonly, strong) NSUserNotificationCenter *defaultUserNotificationCenter;
@property (assign) id<NSUserNotificationCenterDelegate> delegate;
- (void)deliverNotification:(NSUserNotification *)notification;
@property (readonly, copy) NSArray *deliveredNotifications;
- (void)removeDeliveredNotification:(NSUserNotification *)notification;
- (void)removeAllDeliveredNotifications;
@end

#endif
