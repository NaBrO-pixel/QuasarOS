/* NSURL, NSURLComponents and NSURLQueryItem, bridged with CFURL
 * (docs/FOUNDATION.md F3a), built with -fobjc-arc and -fobjc-exceptions.
 * Run from a directory that holds a subdirectory "sub" (run.sh makes it). */
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>

static void raises(const char *what, void (^block)(void)) {
    @try {
        block();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}
static const char *s(id v) { return v ? [[v description] UTF8String] : "(nil)"; }

static void parts(void) {
    NSURL *u = [NSURL URLWithString:@"https://us%20er:pw@example.org:8443/a/b%20c/d.tar.gz?x=1&y=%26#frag"];
    printf("scheme %s host %s port %s user %s password %s\n", s(u.scheme), s(u.host), s(u.port), s(u.user), s(u.password));
    printf("path %s query %s fragment %s\n", s(u.path), s(u.query), s(u.fragment));
    printf("last %s ext %s components %s\n", s(u.lastPathComponent), s(u.pathExtension),
           [[u.pathComponents componentsJoinedByString:@"|"] UTF8String]);
    printf("resource %s file %d dir %d\n", s(u.resourceSpecifier), u.isFileURL, u.hasDirectoryPath);
    NSURL *v6 = [NSURL URLWithString:@"http://[::1]:80/"];
    printf("ipv6 %s %s path %s dir %d\n", s(v6.host), s(v6.port), s(v6.path), v6.hasDirectoryPath);
    NSURL *bare = [NSURL URLWithString:@"mailto:someone@example.org"];
    printf("mailto %s host %s path %s resource %s\n", s(bare.scheme), s(bare.host), s(bare.path), s(bare.resourceSpecifier));
    printf("no path '%s' components %lu\n", [NSURL URLWithString:@"http://h"].path.UTF8String,
           (unsigned long)[NSURL URLWithString:@"http://h"].pathComponents.count);
}

static void relative(void) {
    NSURL *b = [NSURL URLWithString:@"http://a/b/c/d;p?q"];
    NSString *refs[] = {@"g", @"../g", @"?y", @"#s", @"//g", @"../../../g", @"g;x?y#s", @""};
    for (int i = 0; i < 8; i++) {
        NSURL *r = [NSURL URLWithString:refs[i] relativeToURL:b];
        printf("'%s' -> %s\n", refs[i].UTF8String, r.absoluteString.UTF8String);
    }
    NSURL *r = [NSURL URLWithString:@"x/y?z" relativeToURL:b];
    printf("relative %s base %s path %s relativePath %s query %s\n", r.relativeString.UTF8String, r.baseURL.absoluteString.UTF8String,
           s(r.path), s(r.relativePath), s(r.query));
    printf("description %s\n", r.description.UTF8String);
    printf("absoluteURL base %d equal %d %d\n", r.absoluteURL.baseURL == nil, [r isEqual:[NSURL URLWithString:@"x/y?z" relativeToURL:b]],
           [r isEqual:r.absoluteURL]);
}

static void edits(void) {
    NSURL *u = [NSURL URLWithString:@"http://h/a/b?q#f"];
    printf("append %s\n", [u URLByAppendingPathComponent:@"c d"].absoluteString.UTF8String);
    printf("append dir %s\n", [u URLByAppendingPathComponent:@"c" isDirectory:YES].absoluteString.UTF8String);
    printf("delete %s %s %s\n", u.URLByDeletingLastPathComponent.absoluteString.UTF8String,
           [NSURL URLWithString:@"http://h/a/b/"].URLByDeletingLastPathComponent.absoluteString.UTF8String,
           [NSURL URLWithString:@"file:///"].URLByDeletingLastPathComponent.absoluteString.UTF8String);
    NSURL *f = [NSURL URLWithString:@"file:///tmp/archive.tar.gz"];
    printf("extension %s %s %s\n", [f URLByAppendingPathExtension:@"bak"].path.UTF8String, f.URLByDeletingPathExtension.path.UTF8String,
           [NSURL URLWithString:@"file:///tmp/dir/"].URLByDeletingPathExtension.absoluteString.UTF8String);
    printf("standardized %s\n", [NSURL URLWithString:@"http://h/a/./b/../c/"].standardizedURL.absoluteString.UTF8String);
}

static void files(void) {
    NSURL *f = [NSURL fileURLWithPath:@"/tmp/a b/ünï#.txt"];
    printf("file %s path %s file %d\n", f.absoluteString.UTF8String, f.path.UTF8String, f.isFileURL);
    printf("representation %s\n", f.fileSystemRepresentation);
    char buf[8];
    printf("small buffer %d\n", [f getFileSystemRepresentation:buf maxLength:sizeof buf]);
    printf("dir %s %s\n", [NSURL fileURLWithPath:@"/tmp/x" isDirectory:YES].absoluteString.UTF8String,
           [NSURL fileURLWithPath:@"/"].absoluteString.UTF8String);
    char cwdbuf[4096];
    NSURL *rel = [NSURL fileURLWithPath:@"sub"];
    printf("relative %s dir %d base is cwd %d path ends %d\n", rel.relativeString.UTF8String, rel.hasDirectoryPath,
           [rel.baseURL.path isEqualToString:@(getcwd(cwdbuf, sizeof cwdbuf))],
           [rel.path hasSuffix:@"/sub"]);
    NSURL *cwd = rel.baseURL;
    printf("append existing dir %d file %d\n", [cwd URLByAppendingPathComponent:@"sub"].hasDirectoryPath,
           [cwd URLByAppendingPathComponent:@"nothing-here"].hasDirectoryPath);
    printf("components %s\n", [NSURL fileURLWithPathComponents:@[ @"/", @"usr", @"lib" ]].absoluteString.UTF8String);
    printf("representation url %s\n", [NSURL fileURLWithFileSystemRepresentation:"/a b" isDirectory:NO relativeToURL:nil].absoluteString.UTF8String);
    printf("not a file %d\n", [NSURL URLWithString:@"http://h/x"].fileSystemRepresentation == NULL);
}

static void components(void) {
    NSURLComponents *c = [NSURLComponents componentsWithString:@"https://u@h.example:8080/p%20q?a=1&b=x%3Dy&c#top"];
    printf("components %s %s %s %s %s %s %s\n", s(c.scheme), s(c.user), s(c.host), s(c.port), s(c.path), s(c.query), s(c.fragment));
    printf("encoded %s %s\n", s(c.percentEncodedPath), s(c.percentEncodedQuery));
    for (NSURLQueryItem *it in c.queryItems) printf("item %s = %s\n", s(it.name), s(it.value));
    c.path = @"/new path/ü";
    c.host = @"::1";
    c.port = nil;
    c.queryItems = @[ [NSURLQueryItem queryItemWithName:@"k&=" value:@"v&=+ "], [NSURLQueryItem queryItemWithName:@"flag" value:nil] ];
    c.fragment = @"a b";
    printf("rebuilt %s\n", c.string.UTF8String);
    printf("url %s\n", c.URL.absoluteString.UTF8String);
    NSURLComponents *e = [NSURLComponents new];
    e.scheme = @"file";
    e.path = @"/x";
    printf("empty host %s\n", s(e.string));
    e.host = @"";
    printf("with host %s\n", s(e.string));
    NSURLComponents *bad = [NSURLComponents new];
    bad.host = @"h";
    bad.path = @"relative";
    printf("relative path with a host %s\n", s(bad.string));
    NSURLComponents *r = [NSURLComponents componentsWithURL:[NSURL URLWithString:@"../x?q" relativeToURL:[NSURL URLWithString:@"http://h/a/b/c"]]
                                    resolvingAgainstBaseURL:YES];
    printf("resolved %s\n", r.string.UTF8String);
    printf("copy %s\n", [[r copy] string].UTF8String);
    printf("item equal %d %d\n", [[NSURLQueryItem queryItemWithName:@"a" value:@"b"] isEqual:[NSURLQueryItem queryItemWithName:@"a" value:@"b"]],
           [[NSURLQueryItem queryItemWithName:@"a" value:nil] isEqual:[NSURLQueryItem queryItemWithName:@"a" value:@""]]);
}

static void encoding(void) {
    NSString *t = @"a b/c?d#e&f=ü";
    printf("query %s\n", [t stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet].UTF8String);
    printf("path %s\n", [t stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet].UTF8String);
    printf("host %s\n", [t stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLHostAllowedCharacterSet].UTF8String);
    printf("user %s\n", [@"a:b@c" stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLUserAllowedCharacterSet].UTF8String);
    printf("decode %s bad %s %s\n", [@"a%20b%C3%BC" stringByRemovingPercentEncoding].UTF8String, s([@"%zz" stringByRemovingPercentEncoding]),
           s([@"%FF" stringByRemovingPercentEncoding]));
    printf("sets %d %d %d\n", [NSCharacterSet.URLPathAllowedCharacterSet characterIsMember:';'],
           [NSCharacterSet.URLQueryAllowedCharacterSet characterIsMember:'?'], [NSCharacterSet.URLFragmentAllowedCharacterSet characterIsMember:'#']);
}

static void cf(void) {
    CFURLRef u = CFURLCreateWithString(NULL, CFSTR("http://h/a%20b/c.txt?q=%41#f"), NULL);
    NSURL *ns = (__bridge NSURL *)u;
    CFStringRef path = CFURLCopyPath(u), fs = CFURLCopyFileSystemPath(u, kCFURLPOSIXPathStyle);
    CFStringRef q0 = CFURLCopyQueryString(u, NULL), q1 = CFURLCopyQueryString(u, CFSTR("")), last = CFURLCopyLastPathComponent(u);
    CFStringRef ext = CFURLCopyPathExtension(u), spec = CFURLCopyResourceSpecifier(u), net = CFURLCopyNetLocation(u);
    printf("CF %d %s %s %s %s %s %s %s %s port %d\n", [ns isKindOfClass:[NSURL class]], s((__bridge id)path), s((__bridge id)fs),
           s((__bridge id)q0), s((__bridge id)q1), s((__bridge id)last), s((__bridge id)ext), s((__bridge id)spec), s((__bridge id)net),
           (int)CFURLGetPortNumber(u));
    Boolean isAbs = 0;
    CFStringRef strict = CFURLCopyStrictPath(u, &isAbs);
    printf("strict %s %d decomposable %d %d\n", s((__bridge id)strict), isAbs, CFURLCanBeDecomposed(u),
           CFURLCanBeDecomposed((__bridge CFURLRef)[NSURL URLWithString:@"mailto:x@y"]));
    CFURLRef f = CFURLCreateWithFileSystemPath(NULL, CFSTR("/tmp/x y"), kCFURLPOSIXPathStyle, 1);
    UInt8 out[64];
    printf("CF file %s %d %s\n", s((__bridge id)CFURLGetString(f)), CFURLGetFileSystemRepresentation(f, 1, out, sizeof out), out);
    CFURLRef back = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)"/etc/hosts", 10, 0);
    CFURLRef child = CFURLCreateCopyAppendingPathComponent(NULL, f, CFSTR("z"), 0);
    CFStringRef esc = CFURLCreateStringByAddingPercentEscapes(NULL, CFSTR("a b&c"), NULL, CFSTR("&"), kCFStringEncodingUTF8);
    CFStringRef unesc = CFURLCreateStringByReplacingPercentEscapes(NULL, CFSTR("a%20b%26"), CFSTR("&"));
    printf("CF more %s %s %s %s bad %d hfs %d\n", s((__bridge id)CFURLGetString(back)), s((__bridge id)CFURLGetString(child)),
           s((__bridge id)esc), s((__bridge id)unesc), CFURLCreateWithString(NULL, CFSTR("a b"), NULL) == NULL,
           CFURLCopyFileSystemPath(u, kCFURLHFSPathStyle) == NULL);
    CFRelease(esc);
    CFRelease(unesc);
    CFRelease(child);
    CFRelease(back);
    CFRelease(f);
    CFRelease(strict);
    CFRelease(net);
    CFRelease(spec);
    CFRelease(ext);
    CFRelease(last);
    CFRelease(q1);
    CFRelease(q0);
    CFRelease(fs);
    CFRelease(path);
    CFRelease(u);
}

static void errors(void) {
    printf("refused %d %d %d %d %d\n", [NSURL URLWithString:@"http://a b"] == nil, [NSURL URLWithString:@"%zz"] == nil,
           [NSURL URLWithString:@"http://h:x/"] == nil, [NSURL URLWithString:@"ü"] == nil, [NSURLComponents componentsWithString:@"a b"] == nil);
    raises("nil string", ^{ (void)[NSURL URLWithString:(NSString *)nil]; });
    raises("nil path", ^{ (void)[NSURL fileURLWithPath:(NSString *)nil]; });
    raises("empty path", ^{ (void)[NSURL fileURLWithPath:@""]; });
    raises("bad base", ^{ (void)[NSURL URLWithString:@"x" relativeToURL:(NSURL *)@"http://h/"]; });
    raises("bad scheme", ^{ [NSURLComponents new].scheme = @"1x"; });
    raises("bad encoded path", ^{ [NSURLComponents new].percentEncodedPath = @"a b"; });
    raises("bad escape", ^{ [NSURLComponents new].percentEncodedQuery = @"%g0"; });
    raises("negative port", ^{ [NSURLComponents new].port = @-1; });
    raises("bad query items", ^{ [NSURLComponents new].queryItems = @[ @"x" ]; });
    raises("bad allowed set", ^{ (void)[@"x" stringByAddingPercentEncodingWithAllowedCharacters:(NSCharacterSet *)@"x"]; });
}

int main(void) {
    @autoreleasepool {
        parts();
        relative();
        edits();
        files();
        components();
        encoding();
        cf();
        errors();
    }
    return 0;
}
