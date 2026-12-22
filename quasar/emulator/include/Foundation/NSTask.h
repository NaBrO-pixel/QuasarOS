/* Quasar SDK: NSTask and NSPipe (docs/FOUNDATION.md F7d, FD-10). Written
 * for Quasar from Apple's public documentation of Foundation; not an Apple
 * header. Programs run on the Debian host at the paths given; Mach-O
 * programs run through Quasar. */
#ifndef QUASAR_NSTASK_H
#define QUASAR_NSTASK_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSString.h>
#include <Foundation/NSArray.h>
#include <Foundation/NSDictionary.h>
#include <Foundation/NSError.h>
#include <Foundation/NSFileHandle.h>
#include <Foundation/NSURL.h>

typedef NSInteger NSTaskTerminationReason;
enum {
    NSTaskTerminationReasonExit = 1,
    NSTaskTerminationReasonUncaughtSignal = 2
};

@interface NSPipe : NSObject
+ (NSPipe *)pipe;
@property (readonly, retain) NSFileHandle *fileHandleForReading;
@property (readonly, retain) NSFileHandle *fileHandleForWriting;
@end

@class NSTask;

@interface NSTask : NSObject
+ (NSTask *)launchedTaskWithLaunchPath:(NSString *)path arguments:(NSArray *)arguments;
+ (NSTask *)launchedTaskWithExecutableURL:(NSURL *)url arguments:(NSArray *)arguments error:(NSError **)error terminationHandler:(void (^)(NSTask *))terminationHandler;
@property (copy) NSString *launchPath;
@property (copy) NSURL *executableURL;
@property (copy) NSArray *arguments;
@property (copy) NSDictionary *environment;
@property (copy) NSString *currentDirectoryPath;
@property (copy) NSURL *currentDirectoryURL;
@property (retain) id standardInput;
@property (retain) id standardOutput;
@property (retain) id standardError;
@property (copy) void (^terminationHandler)(NSTask *);
@property NSInteger qualityOfService;
- (void)launch;
- (BOOL)launchAndReturnError:(NSError **)error;
- (void)waitUntilExit;
- (void)terminate;
- (void)interrupt;
- (BOOL)suspend;
- (BOOL)resume;
@property (readonly, getter=isRunning) BOOL running;
@property (readonly) int processIdentifier;
@property (readonly) int terminationStatus;
@property (readonly) NSTaskTerminationReason terminationReason;
@end

extern NSString *const NSTaskDidTerminateNotification;

#endif
