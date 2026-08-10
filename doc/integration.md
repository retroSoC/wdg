# Integration Guide

## Clock and Reset

Connect `wdg_clk_i` to an always-on clock independent of the system PLL. Its
declared frequency must match `WDG_CLOCK_HZ`. Connect `wdg_rst_n_i` only to the
power-on/watchdog-domain reset source. Do not feed the watchdog-generated system
reset back into `wdg_rst_n_i`; doing so loses the reset cause and may truncate
the reset pulse.

Feed `reset_req_o` into the system reset controller. The reset controller must
assert system reset asynchronously and deassert it synchronously in every
affected domain. Verify that the pulse is long enough to reach all sinks after
reset-tree implementation.

The APB reset may assert while the watchdog core remains active. Firmware must
therefore treat the watchdog as autonomous after start and restore its APB-side
software state promptly following a system reset.

## Clock-Domain Crossing

The implementation contains the APB/watchdog command and response CDC. Do not
add combinational paths around these mailboxes. Constrain both clocks, declare
them asynchronous, and apply the project's approved synchronizer constraints
to the status synchronizers.

## Interrupt and Reset Routing

Route `irq_o` to a maskable management interrupt. Route `reset_req_o` only to
the reset controller, not to an interrupt input. The interrupt is advisory;
timeout reset remains functional when the interrupt is disabled or software is
stalled.

## Product-Level Requirements

- Verify independent-clock availability and accuracy over voltage and
  temperature.
- Define boot-time cause logging and watchdog restart policy.
- Decide whether debug freeze is permitted for each lifecycle state.
- Analyze behavior during low-power entry and clock-source switching.
- Add clock-failure monitoring externally when required by the safety concept.
- Constrain and verify reset assertion/deassertion at gate level.
