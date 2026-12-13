// quasar.appkit: NovaC binding for Quasar's AppKit subset, which is
// NSBeep only (docs/FRAMEWORKS.md §7). AppKit classes need the
// Objective-C runtime (docs/OBJC_RUNTIME.md).
@mode(controlled) module quasar.appkit;

extern "C" {
    public void NSBeep();
}
