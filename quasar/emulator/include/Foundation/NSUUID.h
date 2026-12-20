/* Quasar SDK: NSUUID (docs/FOUNDATION.md F1). Written for Quasar from
 * Apple's public documentation of Foundation; not an Apple header. */
#ifndef QUASAR_NSUUID_H
#define QUASAR_NSUUID_H

#include <Foundation/NSObjCRuntime.h>

@class NSString;

#ifndef QUASAR_UUID_T
#define QUASAR_UUID_T
typedef unsigned char uuid_t[16];
#endif

@interface NSUUID : NSObject
+ (instancetype)UUID;
- (instancetype)init;
/* nil unless the string is "E621E1F8-C36C-495A-93FC-0C247A3E6E5F" (either case). */
- (instancetype)initWithUUIDString:(NSString *)string;
- (instancetype)initWithUUIDBytes:(const uuid_t)bytes;
- (void)getUUIDBytes:(uuid_t)uuid;
/* Uppercase. */
@property (readonly, copy) NSString *UUIDString;
- (NSComparisonResult)compare:(NSUUID *)otherUUID;
- (id)copyWithZone:(NSZone *)zone;
@end

#endif
