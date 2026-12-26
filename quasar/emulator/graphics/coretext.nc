// emulator.graphics.coretext: the CoreText framework's symbol table
// (docs/FRAMEWORKS.md §6b): fonts and descriptors (font.nc), lines and
// glyph runs (line.nc), paragraph styles (paragraph.nc), framesetters
// and frames (frame.nc).
@mode(controlled) module emulator.graphics.coretext;
import emulator.graphics.font;
import emulator.graphics.frame;
import emulator.graphics.line;
import emulator.graphics.paragraph;

public void init() {
    font.init();
    line.init();
    paragraph.init();
    frame.init();
}

public constexpr u32 COUNT = font.COUNT + line.COUNT + paragraph.COUNT + frame.COUNT;

public str<'static> name(u32 i) {
    if (i < font.COUNT) return font.name(i);
    u32 k = i - font.COUNT;
    if (k < line.COUNT) return line.name(k);
    k = k - line.COUNT;
    if (k < paragraph.COUNT) return paragraph.name(k);
    return frame.name(k - paragraph.COUNT);
}

public optional<u64> lookup(str n) {
    if (font.lookup(n) is some(a)) return some(a);
    if (line.lookup(n) is some(b)) return some(b);
    if (paragraph.lookup(n) is some(c)) return some(c);
    return frame.lookup(n);
}

public bool is_data(str n) {
    return font.is_data(n) || line.is_data(n);
}
