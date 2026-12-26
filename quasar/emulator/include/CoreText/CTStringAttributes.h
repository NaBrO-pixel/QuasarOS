/* Quasar SDK: attributed-string keys CoreText draws (docs/FRAMEWORKS.md
 * §6b). Other keys are kept in the runs' attributes but not drawn. */
#ifndef QUASAR_CTSTRINGATTRIBUTES_H
#define QUASAR_CTSTRINGATTRIBUTES_H

#include <CoreFoundation/CoreFoundation.h>

CF_EXTERN_C_BEGIN

extern const CFStringRef kCTFontAttributeName;                       /* CTFontRef; Helvetica 12 if missing */
extern const CFStringRef kCTForegroundColorAttributeName;            /* CGColorRef; black if missing */
extern const CFStringRef kCTForegroundColorFromContextAttributeName; /* CFBoolean: the context's fill colour */
extern const CFStringRef kCTKernAttributeName;                       /* CFNumber, points between characters (none after the last) */
extern const CFStringRef kCTUnderlineStyleAttributeName;             /* CFNumber: CTUnderlineStyle */
extern const CFStringRef kCTParagraphStyleAttributeName;             /* CTParagraphStyleRef */

typedef SInt32 CTUnderlineStyle;
enum {
    kCTUnderlineStyleNone = 0x00,
    kCTUnderlineStyleSingle = 0x01,
    kCTUnderlineStyleThick = 0x02, /* drawn single */
    kCTUnderlineStyleDouble = 0x09
};

CF_EXTERN_C_END

#endif
