/* Quasar SDK: NSTimer (docs/FOUNDATION.md F5b). Written for Quasar from
 * Apple's public documentation of Foundation; not an Apple header.
 * NSTimer is toll-free bridged with CFRunLoopTimer. */
#ifndef QUASAR_NSTIMER_H
#define QUASAR_NSTIMER_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSDate.h>

@interface NSTimer : NSObject
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)ti target:(id)aTarget selector:(SEL)aSelector userInfo:(id)userInfo repeats:(BOOL)yesOrNo;
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)ti target:(id)aTarget selector:(SEL)aSelector userInfo:(id)userInfo repeats:(BOOL)yesOrNo;
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *timer))block;
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *timer))block;
- (instancetype)initWithFireDate:(NSDate *)date interval:(NSTimeInterval)ti target:(id)t selector:(SEL)s userInfo:(id)ui repeats:(BOOL)rep;
- (instancetype)initWithFireDate:(NSDate *)date interval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *timer))block;
- (void)fire;
- (void)invalidate;
@property (readonly, getter=isValid) BOOL valid;
@property (copy) NSDate *fireDate;
/* 0 for a timer that does not repeat. */
@property (readonly) NSTimeInterval timeInterval;
@property (readonly, retain) id userInfo;
/* Kept, not used. */
@property NSTimeInterval tolerance;
@end

#endif
