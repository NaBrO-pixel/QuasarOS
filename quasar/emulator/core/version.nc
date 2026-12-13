// emulator.core.version: the emulator's version and development phase.
@mode(controlled) module emulator.core.version;

public constexpr u32 MAJOR = 0;
public constexpr u32 MINOR = 1;
public constexpr u32 PATCH = 0;
// The last milestone of docs/ARCHITECTURE.md whose deliverable is complete.
public constexpr u32 PHASE = 5;

public str<'static> label() { return "0.1.0-dev"; }
