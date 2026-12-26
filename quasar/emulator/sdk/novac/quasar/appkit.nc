// quasar.appkit: NovaC binding for Quasar's AppKit C functions, which is
// NSBeep only (docs/FRAMEWORKS.md §7). AppKit's classes (NSFont and the
// other text classes, §7a) are Objective-C; their CoreText counterparts
// are in quasar.coretext.
@mode(controlled) module quasar.appkit;

extern "C" {
    public void NSBeep();
}
