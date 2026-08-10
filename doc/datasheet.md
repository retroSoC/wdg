# WDG V2 Datasheet

## Scope

WDG V2 is an APB4 watchdog timer with an independent watchdog clock domain.
Software configures the watchdog through APB, starts it once, and periodically
services it with a two-key sequence. A timeout, an early window service, or a
malformed service sequence produces a reset request. The early-warning event
can interrupt software before the timeout.

The design is intended for commercial SoC use. It is not independently
clock-monitored, duplicated, lockstep-protected, or safety-certified.

## Architecture

The IP has three principal blocks:

- `wdg_reg` implements the APB register ABI, write validation, configuration
  lock, service sequencer, interrupt state, and command status.
- `apb4_wdg` transfers typed command and response records between APB and
  watchdog clock domains with Common request/acknowledge mailboxes. Status and
  reset cause use explicit synchronizers.
- `wdg_core` owns the prescaler, watchdog counter, terminal-event detection,
  retained cause/count, and reset pulse generation in the watchdog clock
  domain.

The APB and watchdog resets are intentionally separate. An APB/system reset
clears the programming interface but must not stop an already running watchdog.
A watchdog-domain reset represents power-on or loss of the independent clock
domain and clears the core state.

## Interfaces

| Interface or port | Direction | Description |
| --- | --- | --- |
| `apb4` | slave | 32-bit APB4 programming interface. |
| `wdg.wdg_clk_i` | input | Independent watchdog clock. |
| `wdg.wdg_rst_n_i` | input | Active-low watchdog-domain reset. |
| `wdg.debug_halted_i` | input | Synchronized internally; freezes counting only when configured. |
| `wdg.irq_o` | output | Early-warning interrupt after interrupt enable and sticky state. |
| `wdg.reset_req_o` | output | Active-high reset request, asserted for `RESET_PULSE_CYCLES`. |

`PREADY` is always high. Misaligned, unmapped, reserved-value, locked, busy,
and invalid command accesses complete with `PSLVERR`.

## Counter Model

The effective watchdog tick rate is:

```text
watchdog_tick_hz = WDG_CLOCK_HZ / (PRESCALE + 1)
```

`TIMEOUT` is expressed in watchdog ticks and must be at least two. At a
terminal event, the active state clears, the counter clears, the reset cause is
ORed into the retained cause register, the saturating reset count increments,
and `reset_req_o` is asserted for the configured pulse length.

When window mode is enabled, valid service is permitted only when
`COUNT >= WINDOW_MIN`. Service before that point is a terminal early-service
fault. `0 < WINDOW_MIN < TIMEOUT` is required.

When early warning is enabled, the warning becomes active when the remaining
time reaches `EARLY_WARNING`. `0 < EARLY_WARNING < TIMEOUT` is required. A valid
service clears the live warning condition; the interrupt state remains sticky
until software clears it.

## Programming Rules

1. Read `IP_ID`, `IP_VERSION`, and `CAPABILITY` and verify ABI version 2.
2. While inactive and unlocked, program `PRESCALE`, `TIMEOUT`,
   `WINDOW_MIN`, `EARLY_WARNING`, and `CONFIG`.
3. Optionally set `INTR_ENABLE.WARNING`.
4. Write `CTRL.START`. This permanently locks configuration until a watchdog
   domain reset and starts the counter. There is no software stop operation.
5. Service by writing `0x0000A602` followed immediately by `0x0000B480` to
   `SERVICE`. A wrong second write is a terminal bad-service fault.
6. Poll `COMMAND_STATUS.DONE` after commands that cross clock domains and clear
   `DONE`/`ERROR` using write-one-to-clear semantics.

Configuration may also be locked before start by writing one to `CONFIG_LOCK`.
The lock is one-way until APB/system reset. Once START reaches `wdg_core`, its
private configuration snapshot remains immutable even if the APB domain resets.

## Register Map

| Offset | Name | Access | Reset | Description |
| ---: | --- | --- | ---: | --- |
| `0x000` | `CTRL` | WO | `0` | START bit 0, SNAPSHOT bit 1, CLEAR_CAUSE bit 2. Exactly one bit per write. |
| `0x004` | `STATUS` | RO | `0` | Active, lock, window, warning, debug-freeze, and command state. |
| `0x008` | `PRESCALE` | RW | `0` | Bits `[19:0]`; divider is value plus one. |
| `0x00C` | `TIMEOUT` | RW | `0` | Timeout in watchdog ticks. |
| `0x010` | `WINDOW_MIN` | RW | `0` | Earliest permitted service count. |
| `0x014` | `EARLY_WARNING` | RW | `0` | Remaining ticks at which warning asserts. |
| `0x018` | `CONFIG` | RW | `0` | Bit 0 window, bit 1 warning, bit 2 debug freeze. |
| `0x01C` | `CONFIG_LOCK` | RW1S | `0` | One-way configuration lock. |
| `0x020` | `SERVICE` | WO | `0` | Two-key watchdog service port. |
| `0x024` | `COMMAND_STATUS` | RO/W1C | `0` | Done/error plus last opcode and response. |
| `0x028` | `COUNT_SNAPSHOT` | RO | `0` | Count captured by SNAPSHOT. |
| `0x02C` | `EVENT_RAW` | RO | `0` | Unsuppressed live warning event. |
| `0x030` | `INTR_STATE` | RO/W1C | `0` | Sticky warning interrupt state. |
| `0x034` | `INTR_ENABLE` | RW | `0` | Warning interrupt enable. |
| `0x038` | `INTR_TEST` | WO | `0` | Writing bit 0 sets warning interrupt state. |
| `0x03C` | `RESET_CAUSE` | RO | `0` | Timeout bit 0, early service bit 1, bad service bit 2. |
| `0x040` | `RESET_COUNT_SNAPSHOT` | RO | `0` | Saturating reset count captured by SNAPSHOT. |
| `0x044` | `CLOCK_HZ` | RO | parameter | Integration watchdog clock frequency. |
| `0x0F4` | `IP_ID` | RO | `0x57444732` | ASCII-like `WDG2` identifier. |
| `0x0F8` | `IP_VERSION` | RO | `0x00020000` | Version 2.0.0. |
| `0x0FC` | `CAPABILITY` | RO | implementation | ABI version and feature bitmap. |

## Reset Cause and Retention

`RESET_CAUSE` accumulates causes and `RESET_COUNT_SNAPSHOT` reports a
saturating event count. They are retained across APB/system reset because they
live in the watchdog clock domain. They clear on watchdog-domain reset. Software
may issue `CLEAR_CAUSE` only while the watchdog is inactive.

After a watchdog terminal event the watchdog becomes inactive. Boot software
must inspect the cause, record it if needed, clear it, reconfigure, and restart
the watchdog according to product policy.

## Debug Policy

Debug freeze is opt-in. If enabled, a synchronized `debug_halted_i` freezes the
prescaler and watchdog counter without clearing either. Production lifecycle
logic should force debug unavailable or force debug freeze disabled when the
product requires watchdog coverage during debug authentication or field use.
