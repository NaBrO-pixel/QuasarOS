// Importing a binding the SDK does not have is refused by quasar-ncc.
@mode(controlled) module missing_binding;
import quasar.metal;

extern "C" i32 main() { return 0; }
