# Safety and Security Notes

WDG V2 improves resistance to accidental software faults through a one-way
lock, window checking, a two-key service sequence, independent timing, and
retained diagnostic state. These mechanisms do not by themselves establish a
functional-safety integrity level.

Known limitations include a single counter/control implementation, no internal
clock monitor, no configuration parity or ECC, no redundant reset output, and
no authenticated lifecycle control. Debug freeze can intentionally suppress
watchdog progress and must be governed outside the IP.

Safety-oriented products should add independent clock supervision, fault
injection evidence, reset-path diagnostics, protected cause logging, lifecycle
control, and a product-specific FMEDA and safety manual.
