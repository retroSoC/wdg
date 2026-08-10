# Verification Guide

The standalone quality flow provides complementary evidence:

| Gate | Scope |
| --- | --- |
| `make register-check` | Exact offset and scalar parity between SVH and C headers. |
| `make lint` | Full APB wrapper and CDC structure with Verilator. |
| `make test-iverilog` | V2 register behavior after `sv2v` lowering. |
| `make test-verilator` | Native SystemVerilog simulation with asynchronous clocks. |
| `make test-host` | Driver argument validation, command sequencing, and ABI checks. |
| `make synth` | Synthesizability and structural Yosys checks for `wdg_core`. |
| `make formal` | Bounded base case plus k-induction with Bitwuzla. |

The unit test covers identity registers, APB errors, invalid start, one-way
locking, early-window violation, early-warning IRQ, valid service, debug freeze,
bad service, timeout, reset pulse width, APB-reset retention, snapshot, and cause
clear.

The formal harness proves active-state count bounds, configuration immutability,
debug freeze, valid service clearing, bad-service reset causality, retained-cause
monotonicity, and command/response exclusion. Integrators should additionally
run CDC, reset-domain crossing, gate-level reset, and fault-injection campaigns.
