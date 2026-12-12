// Unit tests of emulator.core.text.
@mode(controlled) module test_text;
import emulator.core.text;
import emulator.tests.support.check;

int main(void) {
    check.str_eq(text.trim("  a b \t\r\n"), "a b", "trim both ends");
    check.str_eq(text.trim(""), "", "trim empty");
    check.str_eq(text.trim(" \n\t "), "", "trim all blanks");
    check.that(text.equals("abc", "abc"), "equals same");
    check.that(!text.equals("abc", "abd"), "equals differs");
    check.that(!text.equals("ab", "abc"), "equals length");
    check.that(text.starts_with("prefix=x", "prefix"), "starts_with");
    check.that(!text.starts_with("pre", "prefix"), "starts_with longer prefix");
    check.that(text.starts_with("x", ""), "starts_with empty");
    check.that(text.find("a=b", '=').unwrap() == 1, "find");
    check.that(text.find("ab", '=').is_none(), "find missing");

    text.Fixed f = text.Fixed.empty();
    check.that(f.is_empty(), "Fixed starts empty");
    check.that(f.push("ab") && f.push("cd"), "Fixed push");
    check.str_eq(f.as_str(), "abcd", "Fixed contents");
    check.that(f.set("x"), "Fixed set");
    check.str_eq(f.as_str(), "x", "Fixed set replaces");
    // Filling to exactly FIXED_MAX works; one more byte is refused whole.
    text.Fixed g = text.Fixed.empty();
    u8[64] chunk = {};
    for (usize i = 0; i < 64; i++) chunk[i] = 'z';
    str block = &chunk;
    bool all = true;
    for (usize i = 0; i < text.FIXED_MAX / 64; i++) all = all && g.push(block);
    check.that(all && g.as_str().len == text.FIXED_MAX, "Fixed fills to capacity");
    check.that(!g.push("y"), "Fixed refuses overflow");
    check.that(g.as_str().len == text.FIXED_MAX, "Fixed unchanged after refusal");
    return check.finish("test_text");
}
