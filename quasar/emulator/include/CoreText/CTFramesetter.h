/* Quasar SDK: framesetters (docs/FRAMEWORKS.md §6b). The frame attributes
 * are kept but not used. A constraint of 1e7 or more is unlimited. */
#ifndef QUASAR_CTFRAMESETTER_H
#define QUASAR_CTFRAMESETTER_H

#include <CoreText/CTFrame.h>

CF_EXTERN_C_BEGIN

typedef const struct __CTFramesetter *CTFramesetterRef;

CFTypeID CTFramesetterGetTypeID(void);
CTFramesetterRef CTFramesetterCreateWithAttributedString(CFAttributedStringRef attrString);
CTFrameRef CTFramesetterCreateFrame(CTFramesetterRef framesetter, CFRange stringRange, CGPathRef path, CFDictionaryRef frameAttributes);
CGSize CTFramesetterSuggestFrameSizeWithConstraints(CTFramesetterRef framesetter, CFRange stringRange, CFDictionaryRef frameAttributes,
                                                    CGSize constraints, CFRange *fitRange);

CF_EXTERN_C_END

#endif
