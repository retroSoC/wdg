# WDG V2 Test Plan

| Requirement | Dynamic | Formal | Host C |
| --- | --- | --- | --- |
| APB aligned/mapped access policy | Yes | No | No |
| Configuration legality and lock | Yes | Stable while active | Yes |
| Independent asynchronous clocks | Yes | Abstract single-domain core | No |
| Valid two-key service | Yes | Counter clears | Sequence checked |
| Early/window-invalid service reset | Yes | Reset cause implication | No |
| Malformed service reset | Yes | Reset cause implication | No |
| Early-warning sticky interrupt | Yes | Warning implies active | API checked |
| Debug freeze | Yes | Counter stable | Configuration checked |
| Timeout and reset pulse width | Yes | Reset causality | No |
| Cause/count across APB reset | Yes | Cause monotonic | Snapshot API checked |
| RTL/C register parity | Generated check | Not applicable | Generated check |

Sign-off additions for an SoC integration are CDC analysis, reset-domain
analysis, timing constraints, post-synthesis simulation, software boot/recovery
tests, clock-failure injection, low-power transition tests, and lifecycle/debug
policy tests.
