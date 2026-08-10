/* Copyright (c) 2023-2026 Yuchi Miao <miaoyuchi@ict.ac.cn> */
/* SPDX-License-Identifier: MulanPSL-2.0 */

#include "wdg.h"

#include <stddef.h>

#include "wdg_regs.h"

static volatile uint32_t *wdg_register(uintptr_t base, uint32_t offset) {
    return (volatile uint32_t *)(base + (uintptr_t)offset);
}

static uint32_t wdg_read_register(uintptr_t base, uint32_t offset) {
    return *wdg_register(base, offset);
}

static void wdg_write_register(uintptr_t base, uint32_t offset, uint32_t value) {
    *wdg_register(base, offset) = value;
}

static bool wdg_interrupt_mask_valid(uint32_t mask) { return (mask & ~WDG_INTR_ALL_MASK) == 0U; }

static wdg_status_t wdg_wait_command(uintptr_t base, uint32_t timeout) {
    uint32_t status;

    while (timeout != 0U) {
        status = wdg_read_register(base, WDG_COMMAND_STATUS_OFFSET);
        if ((status & WDG_COMMAND_DONE_MASK) != 0U) {
            wdg_write_register(base, WDG_COMMAND_STATUS_OFFSET, WDG_COMMAND_STATUS_W1C_MASK);
            if ((status & WDG_COMMAND_ERROR_MASK) != 0U) {
                return WDG_STATUS_COMMAND_FAILED;
            }
            return WDG_STATUS_OK;
        }
        --timeout;
    }
    return WDG_STATUS_TIMEOUT;
}

static wdg_status_t wdg_issue_command(uintptr_t base, uint32_t command, uint32_t timeout) {
    if ((wdg_read_register(base, WDG_STATUS_OFFSET) & WDG_STATUS_COMMAND_BUSY_MASK) != 0U) {
        return WDG_STATUS_BUSY;
    }
    wdg_write_register(base, WDG_CTRL_OFFSET, command);
    return wdg_wait_command(base, timeout);
}

wdg_status_t wdg_configure(uintptr_t base, const wdg_config_t *config) {
    uint32_t capability;
    uint32_t config_value = 0U;
    uint32_t status;

    if ((base == (uintptr_t)0U) || (config == NULL) || (config->prescale_divider == 0U) ||
        (config->prescale_divider > (WDG_PRESCALE_VALID_MASK + 1U)) ||
        (config->timeout_ticks < 2U) ||
        (config->window_enable && ((config->window_min_ticks == 0U) ||
                                   (config->window_min_ticks >= config->timeout_ticks))) ||
        (config->early_warning_enable &&
         ((config->early_warning_ticks == 0U) ||
          (config->early_warning_ticks >= config->timeout_ticks)))) {
        return WDG_STATUS_INVALID_ARGUMENT;
    }
    if ((wdg_read_register(base, WDG_IP_ID_OFFSET) != WDG_IP_ID_VALUE) ||
        (wdg_read_register(base, WDG_IP_VERSION_OFFSET) != WDG_IP_VERSION_VALUE)) {
        return WDG_STATUS_INCOMPATIBLE;
    }
    capability = wdg_read_register(base, WDG_CAPABILITY_OFFSET);
    if (((capability & WDG_CAPABILITY_ABI_MASK) >> WDG_CAPABILITY_ABI_SHIFT) != WDG_ABI_VERSION) {
        return WDG_STATUS_INCOMPATIBLE;
    }

    status = wdg_read_register(base, WDG_STATUS_OFFSET);
    if ((status & WDG_STATUS_ACTIVE_MASK) != 0U) {
        return WDG_STATUS_BUSY;
    }
    if ((status & WDG_STATUS_LOCKED_MASK) != 0U) {
        return WDG_STATUS_LOCKED;
    }

    if (config->window_enable) {
        config_value |= WDG_CONFIG_WINDOW_ENABLE_MASK;
    }
    if (config->early_warning_enable) {
        config_value |= WDG_CONFIG_WARNING_ENABLE_MASK;
    }
    if (config->debug_freeze_enable) {
        config_value |= WDG_CONFIG_DEBUG_FREEZE_MASK;
    }

    wdg_write_register(base, WDG_PRESCALE_OFFSET, config->prescale_divider - 1U);
    wdg_write_register(base, WDG_TIMEOUT_OFFSET, config->timeout_ticks);
    wdg_write_register(base, WDG_WINDOW_MIN_OFFSET, config->window_min_ticks);
    wdg_write_register(base, WDG_EARLY_WARNING_OFFSET, config->early_warning_ticks);
    wdg_write_register(base, WDG_CONFIG_OFFSET, config_value);
    wdg_write_register(base, WDG_INTR_STATE_OFFSET, WDG_INTR_ALL_MASK);
    return WDG_STATUS_OK;
}

wdg_status_t wdg_start(uintptr_t base, uint32_t command_timeout) {
    if ((base == (uintptr_t)0U) || (command_timeout == 0U)) {
        return WDG_STATUS_INVALID_ARGUMENT;
    }
    return wdg_issue_command(base, WDG_CTRL_START_MASK, command_timeout);
}

wdg_status_t wdg_service(uintptr_t base, uint32_t command_timeout) {
    if ((base == (uintptr_t)0U) || (command_timeout == 0U)) {
        return WDG_STATUS_INVALID_ARGUMENT;
    }
    if ((wdg_read_register(base, WDG_STATUS_OFFSET) & WDG_STATUS_ACTIVE_MASK) == 0U) {
        return WDG_STATUS_BUSY;
    }
    wdg_write_register(base, WDG_SERVICE_OFFSET, WDG_SERVICE_KEY0_VALUE);
    wdg_write_register(base, WDG_SERVICE_OFFSET, WDG_SERVICE_KEY1_VALUE);
    return wdg_wait_command(base, command_timeout);
}

wdg_status_t wdg_snapshot(uintptr_t base, wdg_snapshot_t *snapshot, uint32_t command_timeout) {
    uint32_t status;
    wdg_status_t result;

    if ((base == (uintptr_t)0U) || (snapshot == NULL) || (command_timeout == 0U)) {
        return WDG_STATUS_INVALID_ARGUMENT;
    }
    result = wdg_issue_command(base, WDG_CTRL_SNAPSHOT_MASK, command_timeout);
    if (result != WDG_STATUS_OK) {
        return result;
    }

    status = wdg_read_register(base, WDG_STATUS_OFFSET);
    snapshot->raw_status = status;
    snapshot->count = wdg_read_register(base, WDG_COUNT_SNAPSHOT_OFFSET);
    snapshot->reset_count = wdg_read_register(base, WDG_RESET_COUNT_SNAPSHOT_OFFSET);
    snapshot->reset_cause = wdg_read_register(base, WDG_RESET_CAUSE_OFFSET);
    snapshot->interrupt_state = wdg_read_register(base, WDG_INTR_STATE_OFFSET);
    snapshot->active = (status & WDG_STATUS_ACTIVE_MASK) != 0U;
    snapshot->config_locked = (status & WDG_STATUS_LOCKED_MASK) != 0U;
    snapshot->window_open = (status & WDG_STATUS_WINDOW_OPEN_MASK) != 0U;
    snapshot->warning_active = (status & WDG_STATUS_WARNING_MASK) != 0U;
    snapshot->debug_frozen = (status & WDG_STATUS_DEBUG_FROZEN_MASK) != 0U;
    return WDG_STATUS_OK;
}

wdg_status_t wdg_clear_reset_cause(uintptr_t base, uint32_t command_timeout) {
    if ((base == (uintptr_t)0U) || (command_timeout == 0U)) {
        return WDG_STATUS_INVALID_ARGUMENT;
    }
    return wdg_issue_command(base, WDG_CTRL_CLEAR_CAUSE_MASK, command_timeout);
}

wdg_status_t wdg_interrupt_enable(uintptr_t base, uint32_t mask) {
    if ((base == (uintptr_t)0U) || !wdg_interrupt_mask_valid(mask)) {
        return WDG_STATUS_INVALID_ARGUMENT;
    }
    wdg_write_register(base, WDG_INTR_ENABLE_OFFSET, mask);
    return WDG_STATUS_OK;
}

wdg_status_t wdg_interrupt_clear(uintptr_t base, uint32_t mask) {
    if ((base == (uintptr_t)0U) || !wdg_interrupt_mask_valid(mask)) {
        return WDG_STATUS_INVALID_ARGUMENT;
    }
    wdg_write_register(base, WDG_INTR_STATE_OFFSET, mask);
    return WDG_STATUS_OK;
}

wdg_status_t wdg_interrupt_test(uintptr_t base, uint32_t mask) {
    if ((base == (uintptr_t)0U) || !wdg_interrupt_mask_valid(mask)) {
        return WDG_STATUS_INVALID_ARGUMENT;
    }
    wdg_write_register(base, WDG_INTR_TEST_OFFSET, mask);
    return WDG_STATUS_OK;
}
