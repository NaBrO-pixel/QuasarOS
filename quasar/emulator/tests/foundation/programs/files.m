/* NSFileManager, NSDirectoryEnumerator, NSFileHandle and reading and
 * writing NSData and NSString with files (docs/FOUNDATION.md F3b), built
 * with -fobjc-arc and -fobjc-exceptions. Works in "ftree" under the
 * current directory (removed first), with names that have spaces and
 * non-ASCII letters. */
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <Foundation/Foundation.h>

static NSFileManager *fm;

static void raises(const char *what, void (^block)(void)) {
    @try {
        block();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}
static const char *s(id v) { return v ? [[v description] UTF8String] : "(nil)"; }
static const char *joined(NSArray *a) { return a ? [[a componentsJoinedByString:@"|"] UTF8String] : "(nil)"; }
/* "code N path P under D/N" for an error, or "no error". */
static void err(const char *what, BOOL ok, NSError *e) {
    if (!e) {
        printf("%s: ok %d no error\n", what, ok);
        return;
    }
    NSError *u = e.userInfo[NSUnderlyingErrorKey];
    NSString *p = e.userInfo[NSFilePathErrorKey];
    printf("%s: ok %d %s %ld path %s under %s %ld\n", what, ok, e.domain.UTF8String, (long)e.code, s(p),
           u ? u.domain.UTF8String : "-", u ? (long)u.code : 0L);
}

static void directories(void) {
    NSError *e = nil;
    BOOL ok = [fm createDirectoryAtPath:@"ftree/a b/ü/deep" withIntermediateDirectories:YES attributes:nil error:&e];
    err("mkdir -p", ok, e);
    e = nil;
    ok = [fm createDirectoryAtPath:@"ftree/a b/ü/deep" withIntermediateDirectories:YES attributes:nil error:&e];
    err("mkdir -p again", ok, e);
    e = nil;
    ok = [fm createDirectoryAtPath:@"ftree/a b" withIntermediateDirectories:NO attributes:nil error:&e];
    err("mkdir existing", ok, e);
    e = nil;
    ok = [fm createDirectoryAtPath:@"ftree/x/y" withIntermediateDirectories:NO attributes:nil error:&e];
    err("mkdir no parent", ok, e);
    e = nil;
    ok = [fm createDirectoryAtPath:@"ftree/m" withIntermediateDirectories:NO
                        attributes:@{NSFilePosixPermissions : @0700} error:&e];
    err("mkdir 0700", ok, e);
    printf("mode %o\n", [[fm attributesOfItemAtPath:@"ftree/m" error:nil][NSFilePosixPermissions] intValue]);
    BOOL dir = NO;
    printf("exists %d dir ", [fm fileExistsAtPath:@"ftree/a b/ü"]);
    [fm fileExistsAtPath:@"ftree/a b/ü" isDirectory:&dir];
    printf("%d missing %d nil %d\n", dir, [fm fileExistsAtPath:@"ftree/none"], [fm fileExistsAtPath:(NSString *)nil]);
}

static void data_files(void) {
    NSData *d = [NSData dataWithBytes:"\x00\x01quasar\xff" length:9];
    printf("write atomic %d\n", [d writeToFile:@"ftree/a b/data.bin" atomically:YES]);
    NSData *r = [NSData dataWithContentsOfFile:@"ftree/a b/data.bin"];
    printf("read %lu equal %d\n", (unsigned long)r.length, [r isEqualToData:d]);
    printf("leftover %lu\n", (unsigned long)[fm contentsOfDirectoryAtPath:@"ftree/a b" error:nil].count);
    printf("missing %s\n", s([NSData dataWithContentsOfFile:@"ftree/none"]));
    NSError *e = nil;
    r = [NSData dataWithContentsOfFile:@"ftree/none" options:0 error:&e];
    err("read missing", r != nil, e);
    e = nil;
    BOOL ok = [d writeToFile:@"ftree/a b/data.bin" options:NSDataWritingWithoutOverwriting error:&e];
    err("without overwriting", ok, e);
    e = nil;
    ok = [d writeToFile:@"ftree/a b/data.bin" options:NSDataWritingAtomic | NSDataWritingWithoutOverwriting error:&e];
    err("atomic without overwriting", ok, e);
    e = nil;
    ok = [d writeToFile:@"ftree/none/x" options:0 error:&e];
    err("write no dir", ok, e);
    e = nil;
    ok = [d writeToFile:@"ftree/a b/data.bin/x" options:NSDataWritingAtomic error:&e];
    err("write under a file", ok, e);
    e = nil;
    r = [NSData dataWithContentsOfFile:@"ftree/a b" options:0 error:&e];
    err("read a directory", r != nil, e);
    NSMutableData *m = [NSMutableData dataWithContentsOfFile:@"ftree/a b/data.bin"];
    [m appendBytes:"!" length:1];
    printf("mutable %lu\n", (unsigned long)m.length);
    NSMutableData *m2 = [[NSMutableData alloc] initWithContentsOfFile:@"ftree/a b/data.bin"];
    [m2 appendBytes:"!!" length:2];
    printf("mutable init %lu\n", (unsigned long)m2.length);
    raises("nil path", ^{ [NSData dataWithContentsOfFile:(NSString *)nil]; });
}

static void string_files(void) {
    NSString *t = @"héllo ü\nline 2\n";
    NSError *e = nil;
    BOOL ok = [t writeToFile:@"ftree/a b/ü/t.txt" atomically:YES encoding:NSUTF8StringEncoding error:&e];
    err("write text", ok, e);
    NSString *r = [NSString stringWithContentsOfFile:@"ftree/a b/ü/t.txt" encoding:NSUTF8StringEncoding error:nil];
    printf("read equal %d length %lu\n", [r isEqualToString:t], (unsigned long)r.length);
    NSStringEncoding used = 0;
    r = [NSString stringWithContentsOfFile:@"ftree/a b/ü/t.txt" usedEncoding:&used error:nil];
    printf("used %lu equal %d\n", (unsigned long)used, [r isEqualToString:t]);
    e = nil;
    r = [NSString stringWithContentsOfFile:@"ftree/a b/ü/t.txt" encoding:NSASCIIStringEncoding error:&e];
    err("read as ASCII", r != nil, e);
    e = nil;
    ok = [t writeToFile:@"ftree/ascii.txt" atomically:NO encoding:NSASCIIStringEncoding error:&e];
    err("write as ASCII", ok, e);
    printf("not written %d\n", [fm fileExistsAtPath:@"ftree/ascii.txt"]);
    [[NSData dataWithBytes:"\xff\xfeh\0i\0" length:6] writeToFile:@"ftree/le.txt" atomically:NO];
    used = 0;
    r = [NSString stringWithContentsOfFile:@"ftree/le.txt" usedEncoding:&used error:nil];
    printf("bom %s used %lx\n", s(r), (unsigned long)used);
    e = nil;
    r = [[NSString alloc] initWithContentsOfFile:@"ftree/none" encoding:NSUTF8StringEncoding error:&e];
    err("init missing", r != nil, e);
    NSMutableString *ms = [NSMutableString stringWithContentsOfFile:@"ftree/a b/ü/t.txt" encoding:NSUTF8StringEncoding error:nil];
    [ms appendString:@"!"];
    printf("mutable %lu\n", (unsigned long)ms.length);
    e = nil;
    r = [NSString stringWithContentsOfFile:@"ftree/le.txt" encoding:12345 error:&e];
    err("unknown encoding", r != nil, e);
}

static void attributes(void) {
    NSError *e = nil;
    NSDictionary *a = [fm attributesOfItemAtPath:@"ftree/a b/data.bin" error:&e];
    printf("type %s size %s links %s\n", s(a[NSFileType]), s(a[NSFileSize]), s(a[NSFileReferenceCount]));
    printf("same type %d date %d owner %d\n", a[NSFileType] == NSFileTypeRegular, [a[NSFileModificationDate] isKindOfClass:[NSDate class]],
           [a[NSFileOwnerAccountID] intValue] == (int)getuid());
    NSDate *when = [NSDate dateWithTimeIntervalSince1970:1700000000.5];
    BOOL ok = [fm setAttributes:@{NSFilePosixPermissions : @0640, NSFileModificationDate : when}
                   ofItemAtPath:@"ftree/a b/data.bin" error:&e];
    a = [fm attributesOfItemAtPath:@"ftree/a b/data.bin" error:nil];
    printf("set %d mode %o mtime %.1f\n", ok, [a[NSFilePosixPermissions] intValue], [a[NSFileModificationDate] timeIntervalSince1970]);
    printf("dir %s\n", s([fm attributesOfItemAtPath:@"ftree/a b" error:nil][NSFileType]));
    e = nil;
    a = [fm attributesOfItemAtPath:@"ftree/none" error:&e];
    err("attributes missing", a != nil, e);
    e = nil;
    ok = [fm setAttributes:@{NSFilePosixPermissions : @0600} ofItemAtPath:@"ftree/none" error:&e];
    err("set missing", ok, e);
    printf("readable %d writable %d executable %d deletable %d\n", [fm isReadableFileAtPath:@"ftree/a b/data.bin"],
           [fm isWritableFileAtPath:@"ftree/a b/data.bin"], [fm isExecutableFileAtPath:@"ftree/a b/data.bin"],
           [fm isDeletableFileAtPath:@"ftree/a b/data.bin"]);
    if (geteuid() != 0) {
        [fm setAttributes:@{NSFilePosixPermissions : @0} ofItemAtPath:@"ftree/a b/data.bin" error:nil];
        e = nil;
        NSData *d = [NSData dataWithContentsOfFile:@"ftree/a b/data.bin" options:0 error:&e];
        printf("no permission %d code %ld under %ld\n", d == nil, (long)e.code, (long)[e.userInfo[NSUnderlyingErrorKey] code]);
        [fm setAttributes:@{NSFilePosixPermissions : @0640} ofItemAtPath:@"ftree/a b/data.bin" error:nil];
    } else {
        printf("no permission 1 code 257 under 13\n");   /* root reads anything */
    }
}

static void listings(void) {
    [@"x" writeToFile:@"ftree/a b/B" atomically:NO encoding:NSUTF8StringEncoding error:nil];
    [@"x" writeToFile:@"ftree/a b/.hidden" atomically:NO encoding:NSUTF8StringEncoding error:nil];
    [@"x" writeToFile:@"ftree/a b/ü/deep/z" atomically:NO encoding:NSUTF8StringEncoding error:nil];
    printf("contents %s\n", joined([fm contentsOfDirectoryAtPath:@"ftree/a b" error:nil]));
    printf("subpaths %s\n", joined([fm subpathsOfDirectoryAtPath:@"ftree/a b" error:nil]));
    printf("subpathsAtPath %s\n", joined([fm subpathsAtPath:@"ftree/a b/ü"]));
    NSError *e = nil;
    NSArray *a = [fm contentsOfDirectoryAtPath:@"ftree/none" error:&e];
    err("list missing", a != nil, e);
    e = nil;
    a = [fm contentsOfDirectoryAtPath:@"ftree/a b/data.bin" error:&e];
    err("list a file", a != nil, e);
    NSDirectoryEnumerator *en = [fm enumeratorAtPath:@"ftree/a b"];
    NSString *p;
    while ((p = [en nextObject])) {
        printf("  %lu %s %s\n", (unsigned long)en.level, p.UTF8String, s(en.fileAttributes[NSFileType]));
        if ([p isEqualToString:@"ü"]) [en skipDescendants];
    }
    printf("enumerator missing %s\n", s([fm enumeratorAtPath:@"ftree/none"]));
    NSURL *dir = [NSURL fileURLWithPath:@"ftree/a b" isDirectory:YES];
    NSArray *urls = [fm contentsOfDirectoryAtURL:dir includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    printf("urls %lu", (unsigned long)urls.count);
    for (NSURL *u in urls) printf(" %s:%d", u.lastPathComponent.UTF8String, u.hasDirectoryPath);
    printf("\n");
    raises("nil directory", ^{ [fm contentsOfDirectoryAtPath:(NSString *)nil error:nil]; });
}

static void links(void) {
    NSError *e = nil;
    BOOL ok = [fm createSymbolicLinkAtPath:@"ftree/link" withDestinationPath:@"a b/data.bin" error:&e];
    err("symlink", ok, e);
    printf("destination %s\n", s([fm destinationOfSymbolicLinkAtPath:@"ftree/link" error:nil]));
    printf("link type %s exists %d\n", s([fm attributesOfItemAtPath:@"ftree/link" error:nil][NSFileType]),
           [fm fileExistsAtPath:@"ftree/link"]);
    e = nil;
    NSString *d = [fm destinationOfSymbolicLinkAtPath:@"ftree/a b/data.bin" error:&e];
    err("destination of a file", d != nil, e);
    [fm createSymbolicLinkAtPath:@"ftree/dangling" withDestinationPath:@"nowhere" error:nil];
    printf("dangling exists %d attributes %d\n", [fm fileExistsAtPath:@"ftree/dangling"],
           [fm attributesOfItemAtPath:@"ftree/dangling" error:nil] != nil);
    e = nil;
    ok = [fm linkItemAtPath:@"ftree/a b/data.bin" toPath:@"ftree/hard" error:&e];
    err("hard link", ok, e);
    printf("links %s\n", s([fm attributesOfItemAtPath:@"ftree/hard" error:nil][NSFileReferenceCount]));
    e = nil;
    ok = [fm linkItemAtPath:@"ftree/none" toPath:@"ftree/hard2" error:&e];
    err("link missing", ok, e);
    e = nil;
    ok = [fm createSymbolicLinkAtPath:@"ftree/link" withDestinationPath:@"x" error:&e];
    err("symlink exists", ok, e);
}

static void copies(void) {
    NSError *e = nil;
    BOOL ok = [fm copyItemAtPath:@"ftree/a b" toPath:@"ftree/copy" error:&e];
    err("copy tree", ok, e);
    printf("copied %s\n", joined([fm subpathsOfDirectoryAtPath:@"ftree/copy" error:nil]));
    printf("same %d mode %o\n", [fm contentsEqualAtPath:@"ftree/a b/data.bin" andPath:@"ftree/copy/data.bin"],
           [[fm attributesOfItemAtPath:@"ftree/copy/data.bin" error:nil][NSFilePosixPermissions] intValue]);
    printf("differ %d\n", [fm contentsEqualAtPath:@"ftree/a b/data.bin" andPath:@"ftree/copy/B"]);
    e = nil;
    ok = [fm copyItemAtPath:@"ftree/a b" toPath:@"ftree/copy" error:&e];
    err("copy onto existing", ok, e);
    e = nil;
    ok = [fm copyItemAtPath:@"ftree/none" toPath:@"ftree/c2" error:&e];
    err("copy missing", ok, e);
    ok = [fm copyItemAtPath:@"ftree/link" toPath:@"ftree/link2" error:nil];
    printf("copy link %d %s\n", ok, s([fm destinationOfSymbolicLinkAtPath:@"ftree/link2" error:nil]));
    e = nil;
    ok = [fm moveItemAtPath:@"ftree/copy" toPath:@"ftree/moved" error:&e];
    err("move", ok, e);
    printf("old %d new %d\n", [fm fileExistsAtPath:@"ftree/copy"], [fm fileExistsAtPath:@"ftree/moved/ü/deep/z"]);
    e = nil;
    ok = [fm moveItemAtPath:@"ftree/none" toPath:@"ftree/m2" error:&e];
    err("move missing", ok, e);
    e = nil;
    ok = [fm moveItemAtPath:@"ftree/moved" toPath:@"ftree/a b" error:&e];
    err("move onto existing", ok, e);
    e = nil;
    ok = [fm removeItemAtPath:@"ftree/moved" error:&e];
    err("remove tree", ok, e);
    printf("removed %d\n", [fm fileExistsAtPath:@"ftree/moved"]);
    e = nil;
    ok = [fm removeItemAtPath:@"ftree/moved" error:&e];
    err("remove missing", ok, e);
    ok = [fm removeItemAtPath:@"ftree/dangling" error:nil];
    printf("remove dangling %d\n", ok);
    printf("create %d", [fm createFileAtPath:@"ftree/new" contents:[@"abc" dataUsingEncoding:NSUTF8StringEncoding]
                                  attributes:@{NSFilePosixPermissions : @0600}]);
    printf(" contents %s mode %o empty %d\n",
           [[NSString alloc] initWithData:[fm contentsAtPath:@"ftree/new"] encoding:NSUTF8StringEncoding].UTF8String,
           [[fm attributesOfItemAtPath:@"ftree/new" error:nil][NSFilePosixPermissions] intValue],
           [fm createFileAtPath:@"ftree/empty" contents:nil attributes:nil]);
    printf("create in missing %d contents missing %s\n", [fm createFileAtPath:@"ftree/none/x" contents:nil attributes:nil],
           s([fm contentsAtPath:@"ftree/none"]));
    raises("nil copy", ^{ [fm copyItemAtPath:@"ftree/new" toPath:(NSString *)nil error:nil]; });
}

static void urls(void) {
    NSURL *u = [NSURL fileURLWithPath:@"ftree/a b/url.txt"];
    NSError *e = nil;
    BOOL ok = [@"über" writeToURL:u atomically:YES encoding:NSUTF8StringEncoding error:&e];
    err("write url", ok, e);
    printf("read url %s\n", s([NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil]));
    printf("data url %lu\n", (unsigned long)[NSData dataWithContentsOfURL:u].length);
    NSURL *web = [NSURL URLWithString:@"http://example.org/x"];
    e = nil;
    NSData *d = [NSData dataWithContentsOfURL:web options:0 error:&e];
    err("read http", d != nil, e);
    e = nil;
    ok = [[NSData data] writeToURL:web options:0 error:&e];
    err("write http", ok, e);
    e = nil;
    ok = [fm removeItemAtURL:web error:&e];
    err("remove http", ok, e);
    NSURL *copy = [NSURL fileURLWithPath:@"ftree/url copy.txt"];
    printf("copy url %d", [fm copyItemAtURL:u toURL:copy error:nil]);
    printf(" move url %d", [fm moveItemAtURL:copy toURL:[NSURL fileURLWithPath:@"ftree/url moved.txt"] error:nil]);
    printf(" remove url %d\n", [fm removeItemAtURL:[NSURL fileURLWithPath:@"ftree/url moved.txt"] error:nil]);
    printf("mkdir url %d\n", [fm createDirectoryAtURL:[NSURL fileURLWithPath:@"ftree/u/v" isDirectory:YES]
                               withIntermediateDirectories:YES attributes:nil error:nil]);
    NSArray *caches = [fm URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask];
    NSURL *c = caches.firstObject;
    printf("caches %lu file %d dir %d suffix %d\n", (unsigned long)caches.count, c.isFileURL, c.hasDirectoryPath,
           [c.path hasSuffix:@"/Caches"]);
    NSURL *tmp = fm.temporaryDirectory;
    printf("temporary file %d dir %d\n", tmp.isFileURL, tmp.hasDirectoryPath);
    printf("home %d\n", [fm.homeDirectoryForCurrentUser.path isEqualToString:NSHomeDirectory()]);
}

static void directory_changes(void) {
    NSString *start = fm.currentDirectoryPath;
    printf("change %d", [fm changeCurrentDirectoryPath:@"ftree/a b"]);
    printf(" now %d", [fm.currentDirectoryPath hasSuffix:@"/ftree/a b"]);
    printf(" relative %d", [fm fileExistsAtPath:@"data.bin"]);
    printf(" back %d", [fm changeCurrentDirectoryPath:start]);
    printf(" missing %d\n", [fm changeCurrentDirectoryPath:@"ftree/none"]);
    printf("display %s %s\n", [fm displayNameAtPath:@"ftree/a b/data.bin"].UTF8String, [fm displayNameAtPath:@"/"].UTF8String);
    const char *rep = [fm fileSystemRepresentationWithPath:@"ftree/ü"];
    printf("representation %zu %s\n", strlen(rep), s([fm stringWithFileSystemRepresentation:rep length:strlen(rep)]));
}

static void handles(void) {
    printf("missing handle %s\n", s([NSFileHandle fileHandleForReadingAtPath:@"ftree/none"]));
    [fm createFileAtPath:@"ftree/h.txt" contents:nil attributes:nil];
    NSFileHandle *w = [NSFileHandle fileHandleForWritingAtPath:@"ftree/h.txt"];
    [w writeData:[@"hello world" dataUsingEncoding:NSUTF8StringEncoding]];
    printf("offset %llu", w.offsetInFile);
    [w seekToFileOffset:6];
    [w writeData:[@"there" dataUsingEncoding:NSUTF8StringEncoding]];
    printf(" end %llu", [w seekToEndOfFile]);
    [w truncateFileAtOffset:5];
    [w synchronizeFile];
    printf(" after truncate %llu\n", w.offsetInFile);
    [w closeFile];
    raises("write after close", ^{ [w writeData:[NSData data]]; });
    raises("offset after close", ^{ (void)w.offsetInFile; });

    NSFileHandle *r = [NSFileHandle fileHandleForReadingAtPath:@"ftree/h.txt"];
    NSData *d = [r readDataOfLength:3];
    printf("read3 %s offset %llu", s([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]), r.offsetInFile);
    d = [r readDataToEndOfFile];
    printf(" rest %s", s([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]));
    printf(" at end %lu\n", (unsigned long)[r readDataToEndOfFile].length);
    raises("write to a read handle", ^{ [r writeData:[@"x" dataUsingEncoding:NSUTF8StringEncoding]]; });

    NSError *e = nil;
    BOOL ok = [r seekToOffset:1 error:&e];
    d = [r readDataUpToLength:2 error:&e];
    unsigned long long off = 0;
    [r getOffset:&off error:&e];
    printf("new api seek %d read %s offset %llu", ok, s([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]), off);
    [r seekToEndReturningOffset:&off error:&e];
    printf(" end %llu\n", off);
    e = nil;
    ok = [r writeData:[@"x" dataUsingEncoding:NSUTF8StringEncoding] error:&e];
    err("new api write to a read handle", ok, e);
    printf("close %d", [r closeAndReturnError:nil]);
    printf(" again %d\n", [r closeAndReturnError:nil]);
    e = nil;
    d = [r readDataToEndOfFileAndReturnError:&e];
    err("read closed", d != nil, e);

    NSFileHandle *u = [NSFileHandle fileHandleForUpdatingAtPath:@"ftree/h.txt"];
    [u seekToEndOfFile];
    [u writeData:[@"!" dataUsingEncoding:NSUTF8StringEncoding]];
    [u seekToFileOffset:0];
    printf("update %s\n", s([[NSString alloc] initWithData:[u readDataToEndOfFile] encoding:NSUTF8StringEncoding]));

    int fds[2];
    if (pipe(fds) == 0) {
        NSFileHandle *pw = [[NSFileHandle alloc] initWithFileDescriptor:fds[1] closeOnDealloc:YES];
        NSFileHandle *pr = [[NSFileHandle alloc] initWithFileDescriptor:fds[0] closeOnDealloc:YES];
        [pw writeData:[@"pipe" dataUsingEncoding:NSUTF8StringEncoding]];
        printf("pipe available %s fd %d", s([[NSString alloc] initWithData:pr.availableData encoding:NSUTF8StringEncoding]),
               pr.fileDescriptor == fds[0]);
        [pw closeFile];
        printf(" eof %lu\n", (unsigned long)pr.availableData.length);
    }
    printf("null %lu same %d\n", (unsigned long)[NSFileHandle fileHandleWithNullDevice].readDataToEndOfFile.length,
           [NSFileHandle fileHandleWithStandardOutput] == [NSFileHandle fileHandleWithStandardOutput]);
    e = nil;
    NSFileHandle *h = [NSFileHandle fileHandleForReadingFromURL:[NSURL fileURLWithPath:@"ftree/none"] error:&e];
    printf("handle url missing %d code %ld absolute path %d\n", h != nil, (long)e.code,
           [e.userInfo[NSFilePathErrorKey] hasSuffix:@"/ftree/none"] && [e.userInfo[NSFilePathErrorKey] hasPrefix:@"/"]);
    h = [NSFileHandle fileHandleForWritingToURL:[NSURL fileURLWithPath:@"ftree/h.txt"] error:nil];
    printf("handle url %d\n", h != nil);
}

int main(void) {
    @autoreleasepool {
        fm = [NSFileManager defaultManager];
        printf("shared %d\n", fm == [NSFileManager defaultManager]);
        [fm removeItemAtPath:@"ftree" error:nil];
        directories();
        data_files();
        string_files();
        attributes();
        listings();
        links();
        copies();
        urls();
        directory_changes();
        handles();
        printf("cleanup %d\n", [fm removeItemAtPath:@"ftree" error:nil]);
    }
    return 0;
}
