// quasar.coretext: NovaC bindings for Quasar's CoreText subset
// (docs/FRAMEWORKS.md §6b): fonts and descriptors, lines and glyph runs,
// paragraph styles, framesetters and frames. CF types come from
// quasar.corefoundation and geometry from quasar.coregraphics; the
// attributed string is corefoundation's CFAttributedStringRef.
@mode(controlled) module quasar.coretext;
import quasar.corefoundation;
import quasar.coregraphics;

public struct CTFont;
public struct CTFontDescriptor;
public struct CTLine;
public struct CTRun;
public struct CTParagraphStyle;
public struct CTFramesetter;
public struct CTFrame;
public typedef CTFont* CTFontRef;
public typedef CTFontDescriptor* CTFontDescriptorRef;
public typedef CTLine* CTLineRef;
public typedef CTRun* CTRunRef;
public typedef CTParagraphStyle* CTParagraphStyleRef;
public typedef CTFramesetter* CTFramesetterRef;
public typedef CTFrame* CTFrameRef;
public typedef u16 CGGlyph;
public typedef coregraphics.CGFloat CGFloat;

public typedef u32 CTFontSymbolicTraits;
public constexpr CTFontSymbolicTraits kCTFontTraitItalic = 1;
public constexpr CTFontSymbolicTraits kCTFontTraitBold = 2;
public constexpr CTFontSymbolicTraits kCTFontTraitMonoSpace = 1024;
public typedef u32 CTFontUIFontType;
public constexpr CTFontUIFontType kCTFontUIFontNone = 0xffffffff;
public constexpr CTFontUIFontType kCTFontUIFontUser = 0;
public constexpr CTFontUIFontType kCTFontUIFontUserFixedPitch = 1;
public constexpr CTFontUIFontType kCTFontUIFontSystem = 2;
public constexpr CTFontUIFontType kCTFontUIFontEmphasizedSystem = 3;
public constexpr CTFontUIFontType kCTFontUIFontSmallSystem = 4;
public constexpr CTFontUIFontType kCTFontUIFontLabel = 10;
public typedef u32 CTFontOrientation;
public constexpr CTFontOrientation kCTFontOrientationDefault = 0;
public constexpr CTFontOrientation kCTFontOrientationHorizontal = 1;
public typedef u32 CTRunStatus;
public constexpr CTRunStatus kCTRunStatusRightToLeft = 1;
public constexpr CTRunStatus kCTRunStatusNonMonotonic = 2;
public typedef u8 CTTextAlignment;
public constexpr CTTextAlignment kCTTextAlignmentLeft = 0;
public constexpr CTTextAlignment kCTTextAlignmentRight = 1;
public constexpr CTTextAlignment kCTTextAlignmentCenter = 2;
public constexpr CTTextAlignment kCTTextAlignmentJustified = 3;
public constexpr CTTextAlignment kCTTextAlignmentNatural = 4;
public typedef u8 CTLineBreakMode;
public constexpr CTLineBreakMode kCTLineBreakByWordWrapping = 0;
public constexpr CTLineBreakMode kCTLineBreakByCharWrapping = 1;
public constexpr CTLineBreakMode kCTLineBreakByClipping = 2;
public typedef u32 CTParagraphStyleSpecifier;
public constexpr CTParagraphStyleSpecifier kCTParagraphStyleSpecifierAlignment = 0;
public constexpr CTParagraphStyleSpecifier kCTParagraphStyleSpecifierFirstLineHeadIndent = 1;
public constexpr CTParagraphStyleSpecifier kCTParagraphStyleSpecifierHeadIndent = 2;
public constexpr CTParagraphStyleSpecifier kCTParagraphStyleSpecifierTailIndent = 3;
public constexpr CTParagraphStyleSpecifier kCTParagraphStyleSpecifierLineBreakMode = 6;
public constexpr CTParagraphStyleSpecifier kCTParagraphStyleSpecifierLineHeightMultiple = 7;
public constexpr CTParagraphStyleSpecifier kCTParagraphStyleSpecifierMaximumLineHeight = 8;
public constexpr CTParagraphStyleSpecifier kCTParagraphStyleSpecifierMinimumLineHeight = 9;
public constexpr CTParagraphStyleSpecifier kCTParagraphStyleSpecifierParagraphSpacing = 11;
public constexpr CTParagraphStyleSpecifier kCTParagraphStyleSpecifierParagraphSpacingBefore = 12;
public constexpr CTParagraphStyleSpecifier kCTParagraphStyleSpecifierLineSpacingAdjustment = 16;
@repr(C) public struct CTParagraphStyleSetting {
    public CTParagraphStyleSpecifier spec;
    public usize valueSize;
    public const c_void* value;
}

extern "C" {
    public static corefoundation.CFStringRef kCTFontAttributeName;
    public static corefoundation.CFStringRef kCTForegroundColorAttributeName;
    public static corefoundation.CFStringRef kCTForegroundColorFromContextAttributeName;
    public static corefoundation.CFStringRef kCTKernAttributeName;
    public static corefoundation.CFStringRef kCTUnderlineStyleAttributeName;
    public static corefoundation.CFStringRef kCTParagraphStyleAttributeName;
    public static corefoundation.CFStringRef kCTFontNameAttribute;
    public static corefoundation.CFStringRef kCTFontFamilyNameAttribute;
    public static corefoundation.CFStringRef kCTFontStyleNameAttribute;
    public static corefoundation.CFStringRef kCTFontSizeAttribute;
    public static corefoundation.CFStringRef kCTFontTraitsAttribute;
    public static corefoundation.CFStringRef kCTFontSymbolicTrait;
    public static corefoundation.CFStringRef kCTFontWeightTrait;

    public corefoundation.CFTypeID CTFontGetTypeID();
    public CTFontRef CTFontCreateWithName(corefoundation.CFStringRef name, CGFloat size, const coregraphics.CGAffineTransform* matrix);
    public CTFontRef CTFontCreateWithNameAndOptions(corefoundation.CFStringRef name, CGFloat size, const coregraphics.CGAffineTransform* matrix, u64 options);
    public CTFontRef CTFontCreateWithFontDescriptor(CTFontDescriptorRef d, CGFloat size, const coregraphics.CGAffineTransform* matrix);
    public CTFontRef CTFontCreateUIFontForLanguage(CTFontUIFontType t, CGFloat size, corefoundation.CFStringRef language);
    public CTFontRef CTFontCreateCopyWithAttributes(CTFontRef f, CGFloat size, const coregraphics.CGAffineTransform* matrix, CTFontDescriptorRef attributes);
    public CTFontRef CTFontCreateCopyWithSymbolicTraits(CTFontRef f, CGFloat size, const coregraphics.CGAffineTransform* matrix, CTFontSymbolicTraits value, CTFontSymbolicTraits mask);
    public CTFontRef CTFontCreateCopyWithFamily(CTFontRef f, CGFloat size, const coregraphics.CGAffineTransform* matrix, corefoundation.CFStringRef family);
    public CTFontDescriptorRef CTFontCopyFontDescriptor(CTFontRef f);
    public corefoundation.CFTypeRef CTFontCopyAttribute(CTFontRef f, corefoundation.CFStringRef attribute);
    public CGFloat CTFontGetSize(CTFontRef f);
    public coregraphics.CGAffineTransform CTFontGetMatrix(CTFontRef f);
    public CTFontSymbolicTraits CTFontGetSymbolicTraits(CTFontRef f);
    public corefoundation.CFStringRef CTFontCopyPostScriptName(CTFontRef f);
    public corefoundation.CFStringRef CTFontCopyFamilyName(CTFontRef f);
    public corefoundation.CFStringRef CTFontCopyFullName(CTFontRef f);
    public corefoundation.CFStringRef CTFontCopyDisplayName(CTFontRef f);
    public CGFloat CTFontGetAscent(CTFontRef f);
    public CGFloat CTFontGetDescent(CTFontRef f);
    public CGFloat CTFontGetLeading(CTFontRef f);
    public u32 CTFontGetUnitsPerEm(CTFontRef f);
    public CGFloat CTFontGetCapHeight(CTFontRef f);
    public CGFloat CTFontGetXHeight(CTFontRef f);
    public CGFloat CTFontGetUnderlinePosition(CTFontRef f);
    public CGFloat CTFontGetUnderlineThickness(CTFontRef f);
    public CGFloat CTFontGetSlantAngle(CTFontRef f);
    public bool CTFontGetGlyphsForCharacters(CTFontRef f, const corefoundation.UniChar* characters, CGGlyph* glyphs, corefoundation.CFIndex count);
    public f64 CTFontGetAdvancesForGlyphs(CTFontRef f, CTFontOrientation o, const CGGlyph* glyphs, coregraphics.CGSize* advances, corefoundation.CFIndex count);
    public coregraphics.CGRect CTFontGetBoundingRectsForGlyphs(CTFontRef f, CTFontOrientation o, const CGGlyph* glyphs, coregraphics.CGRect* rects, corefoundation.CFIndex count);
    public corefoundation.CFArrayRef CTFontManagerCopyAvailableFontFamilyNames();

    public corefoundation.CFTypeID CTFontDescriptorGetTypeID();
    public CTFontDescriptorRef CTFontDescriptorCreateWithNameAndSize(corefoundation.CFStringRef name, CGFloat size);
    public CTFontDescriptorRef CTFontDescriptorCreateWithAttributes(corefoundation.CFDictionaryRef attributes);
    public CTFontDescriptorRef CTFontDescriptorCreateCopyWithAttributes(CTFontDescriptorRef d, corefoundation.CFDictionaryRef attributes);
    public CTFontDescriptorRef CTFontDescriptorCreateCopyWithFamily(CTFontDescriptorRef d, corefoundation.CFStringRef family);
    public CTFontDescriptorRef CTFontDescriptorCreateCopyWithSymbolicTraits(CTFontDescriptorRef d, CTFontSymbolicTraits value, CTFontSymbolicTraits mask);
    public corefoundation.CFDictionaryRef CTFontDescriptorCopyAttributes(CTFontDescriptorRef d);
    public corefoundation.CFTypeRef CTFontDescriptorCopyAttribute(CTFontDescriptorRef d, corefoundation.CFStringRef attribute);

    public corefoundation.CFTypeID CTLineGetTypeID();
    public CTLineRef CTLineCreateWithAttributedString(corefoundation.CFAttributedStringRef s);
    public corefoundation.CFArrayRef CTLineGetGlyphRuns(CTLineRef l);
    public corefoundation.CFIndex CTLineGetGlyphCount(CTLineRef l);
    public corefoundation.CFRange CTLineGetStringRange(CTLineRef l);
    public f64 CTLineGetTypographicBounds(CTLineRef l, CGFloat* ascent, CGFloat* descent, CGFloat* leading);
    public coregraphics.CGRect CTLineGetImageBounds(CTLineRef l, coregraphics.CGContextRef c);
    public f64 CTLineGetTrailingWhitespaceWidth(CTLineRef l);
    public corefoundation.CFIndex CTLineGetStringIndexForPosition(CTLineRef l, coregraphics.CGPoint position);
    public CGFloat CTLineGetOffsetForStringIndex(CTLineRef l, corefoundation.CFIndex index, CGFloat* secondary);
    public f64 CTLineGetPenOffsetForFlush(CTLineRef l, CGFloat flush, f64 width);
    public void CTLineDraw(CTLineRef l, coregraphics.CGContextRef c);

    public corefoundation.CFTypeID CTRunGetTypeID();
    public corefoundation.CFIndex CTRunGetGlyphCount(CTRunRef r);
    public corefoundation.CFDictionaryRef CTRunGetAttributes(CTRunRef r);
    public CTRunStatus CTRunGetStatus(CTRunRef r);
    public corefoundation.CFRange CTRunGetStringRange(CTRunRef r);
    public const CGGlyph* CTRunGetGlyphsPtr(CTRunRef r);
    public const coregraphics.CGPoint* CTRunGetPositionsPtr(CTRunRef r);
    public const coregraphics.CGSize* CTRunGetAdvancesPtr(CTRunRef r);
    public const corefoundation.CFIndex* CTRunGetStringIndicesPtr(CTRunRef r);
    public void CTRunGetGlyphs(CTRunRef r, corefoundation.CFRange range, CGGlyph* out);
    public void CTRunGetPositions(CTRunRef r, corefoundation.CFRange range, coregraphics.CGPoint* out);
    public void CTRunGetAdvances(CTRunRef r, corefoundation.CFRange range, coregraphics.CGSize* out);
    public void CTRunGetStringIndices(CTRunRef r, corefoundation.CFRange range, corefoundation.CFIndex* out);
    public f64 CTRunGetTypographicBounds(CTRunRef r, corefoundation.CFRange range, CGFloat* ascent, CGFloat* descent, CGFloat* leading);

    public corefoundation.CFTypeID CTParagraphStyleGetTypeID();
    public CTParagraphStyleRef CTParagraphStyleCreate(const CTParagraphStyleSetting* settings, usize count);
    public CTParagraphStyleRef CTParagraphStyleCreateCopy(CTParagraphStyleRef p);
    public bool CTParagraphStyleGetValueForSpecifier(CTParagraphStyleRef p, CTParagraphStyleSpecifier spec, usize size, c_void* out);

    public corefoundation.CFTypeID CTFramesetterGetTypeID();
    public CTFramesetterRef CTFramesetterCreateWithAttributedString(corefoundation.CFAttributedStringRef s);
    public CTFrameRef CTFramesetterCreateFrame(CTFramesetterRef fs, corefoundation.CFRange range, coregraphics.CGPathRef path, corefoundation.CFDictionaryRef attributes);
    public coregraphics.CGSize CTFramesetterSuggestFrameSizeWithConstraints(CTFramesetterRef fs, corefoundation.CFRange range, corefoundation.CFDictionaryRef attributes, coregraphics.CGSize constraints, corefoundation.CFRange* fit);
    public corefoundation.CFTypeID CTFrameGetTypeID();
    public corefoundation.CFRange CTFrameGetStringRange(CTFrameRef f);
    public corefoundation.CFRange CTFrameGetVisibleStringRange(CTFrameRef f);
    public coregraphics.CGPathRef CTFrameGetPath(CTFrameRef f);
    public corefoundation.CFDictionaryRef CTFrameGetFrameAttributes(CTFrameRef f);
    public corefoundation.CFArrayRef CTFrameGetLines(CTFrameRef f);
    public void CTFrameGetLineOrigins(CTFrameRef f, corefoundation.CFRange range, coregraphics.CGPoint* origins);
    public void CTFrameDraw(CTFrameRef f, coregraphics.CGContextRef c);
}
