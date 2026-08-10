# Coding Style

RTL uses SystemVerilog, explicit named port connections, `s_`-prefixed local
signals, `_d`/`_q` next-state naming, and Common structural register, counter,
CDC, and reset components. Module ports and macro definitions are manually
column-aligned inside `verilog_format` exclusion regions where required.

Run `make format` after RTL or C edits and `make format-check` before review.
