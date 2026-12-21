/* Quasar SDK: NSNotification and NSNotificationCenter (docs/FOUNDATION.md
 * F5c). Written for Quasar from Apple's public documentation of
 * Foundation; not an Apple header. Declares only what Quasar implements. */
#ifndef QUASAR_NSNOTIFICATION_H
#define QUASAR_NSNOTIFICATION_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSString.h>
#include <Foundation/NSDictionary.h>

@class NSOperationQueue;
typedef NSString *NSNotificationName;

@interface NSNotification : NSObject
@property (readonly, copy) NSNotificationName name;
@property (readonly, retain) id object;
@property (readonly, copy) NSDictionary *userInfo;
- (instancetype)initWithName:(NSNotificationName)name object:(id)object userInfo:(NSDictionary *)userInfo;
+ (instancetype)notificationWithName:(NSNotificationName)aName object:(id)anObject;
+ (instancetype)notificationWithName:(NSNotificationName)aName object:(id)anObject userInfo:(NSDictionary *)aUserInfo;
@end

/* Delivery is synchronous, on the posting thread, in the order the
 * observers were added. Selector observers are not retained. */
@interface NSNotificationCenter : NSObject
@property (class, readonly, strong) NSNotificationCenter *defaultCenter;
- (void)addObserver:(id)observer selector:(SEL)aSelector name:(NSNotificationName)aName object:(id)anObject;
- (void)postNotification:(NSNotification *)notification;
- (void)postNotificationName:(NSNotificationName)aName object:(id)anObject;
- (void)postNotificationName:(NSNotificationName)aName object:(id)anObject userInfo:(NSDictionary *)aUserInfo;
- (void)removeObserver:(id)observer;
- (void)removeObserver:(id)observer name:(NSNotificationName)aName object:(id)anObject;
- (id<NSObject>)addObserverForName:(NSNotificationName)name object:(id)obj queue:(NSOperationQueue *)queue usingBlock:(void (^)(NSNotification *note))block;
@end

#endif
