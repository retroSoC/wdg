// Copyright (c) 2023-2026 Yuchi Miao <miaoyuchi@ict.ac.cn>
// SPDX-License-Identifier: MulanPSL-2.0

package wdg_pkg;

  typedef enum logic [2:0] {
    WDG_CMD_NONE,
    WDG_CMD_START,
    WDG_CMD_SERVICE,
    WDG_CMD_BAD_SERVICE,
    WDG_CMD_SNAPSHOT,
    WDG_CMD_CLEAR_CAUSE
  } wdg_command_e;

  typedef enum logic [2:0] {
    WDG_RSP_OK,
    WDG_RSP_INVALID_CONFIG,
    WDG_RSP_ALREADY_ACTIVE,
    WDG_RSP_NOT_ACTIVE,
    WDG_RSP_CAUSE_BUSY
  } wdg_response_e;

  typedef struct packed {
    wdg_command_e opcode;
    logic [19:0]  prescale;
    logic [31:0]  timeout;
    logic [31:0]  window_min;
    logic [31:0]  early_warning;
    logic [2:0]   config_bits;
  } wdg_command_t;

  typedef struct packed {
    wdg_command_e  opcode;
    wdg_response_e response;
    logic [31:0]   count;
    logic [31:0]   reset_count;
  } wdg_response_t;

endpackage
