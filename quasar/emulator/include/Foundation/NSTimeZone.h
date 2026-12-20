/* Quasar SDK: NSTimeZone (docs/FOUNDATION.md F2). Written for Quasar from
 * Apple's public documentation of Foundation; not an Apple header.
 * Declares only what Quasar implements. NSTimeZone is toll-free bridged
 * with CFTimeZone; zones are the host's tzdata. */
#ifndef QUASAR_NSTIMEZONE_H
#define QUASAR_NSTIMEZONE_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSString.h>
#include <Foundation/NSDate.h>

@class NSArray;
@class NSData;

@interface NSTimeZone : NSObject
+ (instancetype)timeZoneWithName:(NSString *)tzName;
+ (instancetype)timeZoneWithName:(NSString *)tzName data:(NSData *)aData;
/* Only "UTC" and "GMT" are known abbreviations. */
+ (instancetype)timeZoneWithAbbreviation:(NSString *)abbreviation;
+ (instancetype)timeZoneForSecondsFromGMT:(NSInteger)seconds;
@property (class, readonly, copy) NSTimeZone *systemTimeZone;
+ (void)resetSystemTimeZone;
@property (class, copy) NSTimeZone *defaultTimeZone;
@property (class, readonly, copy) NSTimeZone *localTimeZone;
@property (class, readonly, copy) NSArray *knownTimeZoneNames;
- (instancetype)initWithName:(NSString *)tzName;
- (instancetype)initWithName:(NSString *)tzName data:(NSData *)aData;
@property (readonly, copy) NSString *name;
@property (readonly, copy) NSData *data;
@property (readonly) NSInteger secondsFromGMT;
- (NSInteger)secondsFromGMTForDate:(NSDate *)aDate;
@property (readonly, copy) NSString *abbreviation;
- (NSString *)abbreviationForDate:(NSDate *)aDate;
@property (readonly, getter=isDaylightSavingTime) BOOL daylightSavingTime;
- (BOOL)isDaylightSavingTimeForDate:(NSDate *)aDate;
@property (readonly) NSTimeInterval daylightSavingTimeOffset;
- (NSTimeInterval)daylightSavingTimeOffsetForDate:(NSDate *)aDate;
@property (readonly, copy) NSDate *nextDaylightSavingTimeTransition;
- (NSDate *)nextDaylightSavingTimeTransitionAfterDate:(NSDate *)aDate;
- (BOOL)isEqualToTimeZone:(NSTimeZone *)aTimeZone;
- (id)copyWithZone:(NSZone *)zone;
@end

#endif
