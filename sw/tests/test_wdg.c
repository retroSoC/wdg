/* Copyright (c) 2023-2026 Yuchi Miao <miaoyuchi@ict.ac.cn> */
/* SPDX-License-Identifier: MulanPSL-2.0 */

#include "wdg.h"

#include <assert.h>
#include <stddef.h>
#include <stdint.h>

#include "wdg_regs.h"

int main(void) {
    uint32_t registers[65] = {0U};
    const uintptr_t base = (uintptr_t)&registers[0];
    const wdg_config_t config = {
        .prescale_divider = 4U,
        .timeout_ticks = 100U,
        .window_min_ticks = 20U,
        .early_warning_ticks = 10U,
        .window_enable = true,
        .early_warning_enable = true,
        .debug_freeze_enable = false,
    };
    wdg_snapshot_t snapshot;

    registers[WDG_IP_ID_OFFSET / 4U] = WDG_IP_ID_VALUE;
    registers[WDG_IP_VERSION_OFFSET / 4U] = WDG_IP_VERSION_VALUE;
    registers[WDG_CAPABILITY_OFFSET / 4U] =
        (WDG_ABI_VERSION << WDG_CAPABILITY_ABI_SHIFT) | WDG_CAPABILITY_FEATURES;

    assert(wdg_configure(base, &config) == WDG_STATUS_OK);
    assert(registers[WDG_PRESCALE_OFFSET / 4U] == 3U);
    assert(registers[WDG_TIMEOUT_OFFSET / 4U] == 100U);
    assert(registers[WDG_WINDOW_MIN_OFFSET / 4U] == 20U);
    assert(registers[WDG_EARLY_WARNING_OFFSET / 4U] == 10U);
    assert(registers[WDG_CONFIG_OFFSET / 4U] ==
           (WDG_CONFIG_WINDOW_ENABLE_MASK | WDG_CONFIG_WARNING_ENABLE_MASK));

    registers[WDG_COMMAND_STATUS_OFFSET / 4U] = WDG_COMMAND_DONE_MASK;
    assert(wdg_start(base, 1U) == WDG_STATUS_OK);
    assert(registers[WDG_CTRL_OFFSET / 4U] == WDG_CTRL_START_MASK);

    registers[WDG_STATUS_OFFSET / 4U] = WDG_STATUS_ACTIVE_MASK | WDG_STATUS_LOCKED_MASK;
    registers[WDG_COMMAND_STATUS_OFFSET / 4U] = WDG_COMMAND_DONE_MASK;
    assert(wdg_service(base, 1U) == WDG_STATUS_OK);
    assert(registers[WDG_SERVICE_OFFSET / 4U] == WDG_SERVICE_KEY1_VALUE);

    registers[WDG_COMMAND_STATUS_OFFSET / 4U] = WDG_COMMAND_DONE_MASK;
    registers[WDG_COUNT_SNAPSHOT_OFFSET / 4U] = 42U;
    registers[WDG_RESET_COUNT_SNAPSHOT_OFFSET / 4U] = 2U;
    registers[WDG_RESET_CAUSE_OFFSET / 4U] = WDG_CAUSE_TIMEOUT_MASK;
    assert(wdg_snapshot(base, &snapshot, 1U) == WDG_STATUS_OK);
    assert(snapshot.active);
    assert(snapshot.config_locked);
    assert(snapshot.count == 42U);
    assert(snapshot.reset_count == 2U);
    assert(snapshot.reset_cause == WDG_CAUSE_TIMEOUT_MASK);

    assert(wdg_interrupt_enable(base, WDG_INTR_WARNING_MASK) == WDG_STATUS_OK);
    assert(wdg_interrupt_enable(base, UINT32_C(0x80)) == WDG_STATUS_INVALID_ARGUMENT);
    assert(wdg_start((uintptr_t)0U, 1U) == WDG_STATUS_INVALID_ARGUMENT);
    assert(wdg_snapshot(base, NULL, 1U) == WDG_STATUS_INVALID_ARGUMENT);

    return 0;
}
