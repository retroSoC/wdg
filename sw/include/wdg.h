/* Copyright (c) 2023-2026 Yuchi Miao <miaoyuchi@ict.ac.cn> */
/* SPDX-License-Identifier: MulanPSL-2.0 */

#ifndef WDG_H
#define WDG_H

#include <stdbool.h>
#include <stdint.h>

typedef enum {
    WDG_STATUS_OK = 0,
    WDG_STATUS_INVALID_ARGUMENT = -1,
    WDG_STATUS_TIMEOUT = -2,
    WDG_STATUS_BUSY = -3,
    WDG_STATUS_LOCKED = -4,
    WDG_STATUS_INCOMPATIBLE = -5,
    WDG_STATUS_COMMAND_FAILED = -6
} wdg_status_t;

typedef struct {
    uint32_t prescale_divider;
    uint32_t timeout_ticks;
    uint32_t window_min_ticks;
    uint32_t early_warning_ticks;
    bool window_enable;
    bool early_warning_enable;
    bool debug_freeze_enable;
} wdg_config_t;

typedef struct {
    uint32_t raw_status;
    uint32_t count;
    uint32_t reset_count;
    uint32_t reset_cause;
    uint32_t interrupt_state;
    bool active;
    bool config_locked;
    bool window_open;
    bool warning_active;
    bool debug_frozen;
} wdg_snapshot_t;

wdg_status_t wdg_configure(uintptr_t base, const wdg_config_t *config);
wdg_status_t wdg_start(uintptr_t base, uint32_t command_timeout);
wdg_status_t wdg_service(uintptr_t base, uint32_t command_timeout);
wdg_status_t wdg_snapshot(uintptr_t base, wdg_snapshot_t *snapshot, uint32_t command_timeout);
wdg_status_t wdg_clear_reset_cause(uintptr_t base, uint32_t command_timeout);
wdg_status_t wdg_interrupt_enable(uintptr_t base, uint32_t mask);
wdg_status_t wdg_interrupt_clear(uintptr_t base, uint32_t mask);
wdg_status_t wdg_interrupt_test(uintptr_t base, uint32_t mask);

#endif
