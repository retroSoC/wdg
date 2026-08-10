#!/usr/bin/env python3
"""Compare hand-written WDG RTL and C register constants."""

from __future__ import annotations

import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def sv_definitions(path: Path) -> dict[str, int]:
    values: dict[str, int] = {}
    pattern = r"^`define WDG_([A-Z0-9_]+)\s+(?:8|12|32)'h([0-9A-Fa-f_]+)$"
    for match in re.finditer(pattern, path.read_text(encoding="utf-8"), re.MULTILINE):
        values[match.group(1)] = int(match.group(2).replace("_", ""), 16)
    return values


def c_definitions(path: Path) -> dict[str, int]:
    values: dict[str, int] = {}
    pattern = r"^#define WDG_([A-Z0-9_]+)\s+UINT32_C\(0x([0-9A-Fa-f]+)\)$"
    for match in re.finditer(pattern, path.read_text(encoding="utf-8"), re.MULTILINE):
        values[match.group(1)] = int(match.group(2), 16)
    return values


def main() -> int:
    rtl = sv_definitions(ROOT / "rtl" / "wdg_define.svh")
    c_header = c_definitions(ROOT / "sw" / "include" / "wdg_regs.h")
    rtl_offsets = {key: value for key, value in rtl.items() if key.endswith("_OFFSET")}
    c_offsets = {key: value for key, value in c_header.items() if key.endswith("_OFFSET")}
    required_scalars = {
        "CTRL_START_MASK",
        "CTRL_SNAPSHOT_MASK",
        "CTRL_CLEAR_CAUSE_MASK",
        "CTRL_VALID_MASK",
        "PRESCALE_VALID_MASK",
        "CONFIG_WINDOW_ENABLE_MASK",
        "CONFIG_WARNING_ENABLE_MASK",
        "CONFIG_DEBUG_FREEZE_MASK",
        "CONFIG_VALID_MASK",
        "CONFIG_LOCK_MASK",
        "COMMAND_DONE_MASK",
        "COMMAND_ERROR_MASK",
        "COMMAND_STATUS_W1C_MASK",
        "INTR_WARNING_MASK",
        "INTR_VALID_MASK",
        "CAUSE_TIMEOUT_MASK",
        "CAUSE_EARLY_SERVICE_MASK",
        "CAUSE_BAD_SERVICE_MASK",
        "CAUSE_VALID_MASK",
        "SERVICE_KEY0_VALUE",
        "SERVICE_KEY1_VALUE",
        "IP_ID_VALUE",
        "IP_VERSION_VALUE",
        "CAPABILITY_FEATURES",
        "ABI_VERSION",
    }

    if rtl_offsets != c_offsets:
        raise SystemExit(f"register offsets differ: RTL={rtl_offsets}, C={c_offsets}")
    mismatched = sorted(key for key in required_scalars if rtl.get(key) != c_header.get(key))
    if mismatched:
        raise SystemExit(f"register scalar definitions differ: {mismatched}")
    print(f"register parity valid: {len(rtl_offsets)} offsets, {len(required_scalars)} scalars")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
