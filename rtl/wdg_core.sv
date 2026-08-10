// Copyright (c) 2023-2026 Yuchi Miao <miaoyuchi@ict.ac.cn>
// SPDX-License-Identifier: MulanPSL-2.0

module wdg_core #(
    parameter int RESET_PULSE_CYCLES = 8
) (
    // verilog_format: off
    input  logic                       clk_i,
    input  logic                       rst_n_i,
    input  logic                       debug_halted_i,
    input  logic                       command_valid_i,
    output logic                       command_ready_o,
    input  wdg_pkg::wdg_command_t      command_i,
    output logic                       response_valid_o,
    input  logic                       response_ready_i,
    output wdg_pkg::wdg_response_t     response_o,
    output logic                       active_o,
    output logic                       window_open_o,
    output logic                       warning_active_o,
    output logic                       debug_frozen_o,
    output logic [2:0]                 reset_cause_o,
    output logic                       reset_req_o
    // verilog_format: on
);

  import wdg_pkg::*;

  localparam int RESET_PULSE_WIDTH = $clog2(RESET_PULSE_CYCLES + 1);

  logic s_command_accept;
  logic s_start_command;
  logic s_start_valid;
  logic s_service_command;
  logic s_bad_service_command;
  logic s_snapshot_command;
  logic s_clear_cause_command;
  logic s_service_in_window;
  logic s_terminal_timeout;
  logic s_terminal_early_service;
  logic s_terminal_bad_service;
  logic s_terminal_event;
  logic s_count_tick;
  logic s_count_clear;
  logic s_prescale_clear;
  logic s_response_pending_d, s_response_pending_q;
  logic s_active_d, s_active_q;
  logic s_warning_active_d, s_warning_active_q;
  logic [2:0] s_reset_cause_d, s_reset_cause_q;
  logic [19:0] s_prescale_d, s_prescale_q;
  logic [31:0] s_timeout_d, s_timeout_q;
  logic [31:0] s_window_min_d, s_window_min_q;
  logic [31:0] s_early_warning_d, s_early_warning_q;
  logic [2:0] s_config_d, s_config_q;
  logic [19:0] s_prescale_count;
  logic        s_prescale_overflow;
  logic [31:0] s_watchdog_count;
  logic        s_watchdog_overflow;
  logic [31:0] s_reset_count_d, s_reset_count_q;
  logic [RESET_PULSE_WIDTH-1:0] s_reset_pulse_d, s_reset_pulse_q;
  logic [$bits(wdg_response_t)-1:0] s_response_bits_d, s_response_bits_q;
  wdg_response_t s_response_d;

  initial begin
    if (RESET_PULSE_CYCLES < 2) begin
      $fatal(1, "wdg_core: RESET_PULSE_CYCLES must be at least two");
    end
  end

  assign s_command_accept = command_valid_i && command_ready_o;
  assign s_start_command = s_command_accept && (command_i.opcode == WDG_CMD_START);
  assign s_service_command = s_command_accept && (command_i.opcode == WDG_CMD_SERVICE);
  assign s_bad_service_command = s_command_accept && (command_i.opcode == WDG_CMD_BAD_SERVICE);
  assign s_snapshot_command = s_command_accept && (command_i.opcode == WDG_CMD_SNAPSHOT);
  assign s_clear_cause_command = s_command_accept && (command_i.opcode == WDG_CMD_CLEAR_CAUSE);

  assign s_start_valid = (command_i.timeout >= 32'd2) &&
      (!command_i.config_bits[0] || ((command_i.window_min != 0) &&
                               (command_i.window_min < command_i.timeout))) &&
      (!command_i.config_bits[1] || ((command_i.early_warning != 0) &&
                               (command_i.early_warning < command_i.timeout)));
  assign s_service_in_window = !s_config_q[0] || (s_watchdog_count >= s_window_min_q);
  assign debug_frozen_o = s_active_q && s_config_q[2] && debug_halted_i;
  assign s_count_tick = s_active_q && !debug_frozen_o && (s_prescale_count >= s_prescale_q);

  assign s_terminal_early_service = s_service_command && s_active_q && !s_service_in_window;
  assign s_terminal_bad_service = s_bad_service_command && s_active_q;
  assign s_terminal_timeout = s_count_tick &&
      !(s_service_command || s_bad_service_command) &&
      (s_watchdog_count >= (s_timeout_q - 1'b1));
  assign s_terminal_event =
      s_terminal_timeout || s_terminal_early_service || s_terminal_bad_service;

  assign s_count_clear =
      (s_start_command && !s_active_q && s_start_valid) ||
      (s_service_command && s_active_q && s_service_in_window) || s_terminal_event;
  assign s_prescale_clear = !s_active_q || debug_frozen_o || s_count_tick || s_count_clear;

  rs_counter #(
      .DATA_WIDTH(20)
  ) u_prescale_counter (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .clr_i  (s_prescale_clear),
      .en_i   (s_active_q && !debug_frozen_o),
      .load_i (1'b0),
      .down_i (1'b0),
      .dat_i  ('0),
      .dat_o  (s_prescale_count),
      .ovf_o  (s_prescale_overflow)
  );

  rs_counter #(
      .DATA_WIDTH(32)
  ) u_watchdog_counter (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .clr_i  (s_count_clear),
      .en_i   (s_count_tick && !s_terminal_event),
      .load_i (1'b0),
      .down_i (1'b0),
      .dat_i  ('0),
      .dat_o  (s_watchdog_count),
      .ovf_o  (s_watchdog_overflow)
  );

  always_comb begin
    s_active_d         = s_active_q;
    s_warning_active_d = s_warning_active_q;
    s_reset_cause_d    = s_reset_cause_q;
    s_prescale_d       = s_prescale_q;
    s_timeout_d        = s_timeout_q;
    s_window_min_d     = s_window_min_q;
    s_early_warning_d  = s_early_warning_q;
    s_config_d         = s_config_q;
    s_reset_count_d    = s_reset_count_q;
    s_reset_pulse_d    = s_reset_pulse_q;

    if (s_reset_pulse_q != 0) begin
      s_reset_pulse_d = s_reset_pulse_q - 1'b1;
    end

    if (s_start_command && !s_active_q && s_start_valid) begin
      s_active_d         = 1'b1;
      s_warning_active_d = 1'b0;
      s_prescale_d       = command_i.prescale;
      s_timeout_d        = command_i.timeout;
      s_window_min_d     = command_i.window_min;
      s_early_warning_d  = command_i.early_warning;
      s_config_d         = command_i.config_bits;
    end

    if (s_service_command && s_active_q && s_service_in_window) begin
      s_warning_active_d = 1'b0;
    end else if (s_count_tick && s_config_q[1] && !s_terminal_event &&
                 (s_watchdog_count >= (s_timeout_q - s_early_warning_q - 1'b1))) begin
      s_warning_active_d = 1'b1;
    end

    if (s_clear_cause_command && !s_active_q) begin
      s_reset_cause_d = '0;
    end

    if (s_terminal_event) begin
      s_active_d         = 1'b0;
      s_warning_active_d = 1'b0;
      s_reset_pulse_d    = RESET_PULSE_WIDTH'(RESET_PULSE_CYCLES);
      if (!(&s_reset_count_q)) begin
        s_reset_count_d = s_reset_count_q + 1'b1;
      end
      if (s_terminal_timeout) begin
        s_reset_cause_d[0] = 1'b1;
      end
      if (s_terminal_early_service) begin
        s_reset_cause_d[1] = 1'b1;
      end
      if (s_terminal_bad_service) begin
        s_reset_cause_d[2] = 1'b1;
      end
    end
  end

  always_comb begin
    s_response_d             = '0;
    s_response_d.opcode      = command_i.opcode;
    s_response_d.response    = WDG_RSP_OK;
    s_response_d.count       = s_watchdog_count;
    s_response_d.reset_count = s_reset_count_q;

    if (s_start_command && s_active_q) begin
      s_response_d.response = WDG_RSP_ALREADY_ACTIVE;
    end else if (s_start_command && !s_start_valid) begin
      s_response_d.response = WDG_RSP_INVALID_CONFIG;
    end else if ((s_service_command || s_bad_service_command) && !s_active_q) begin
      s_response_d.response = WDG_RSP_NOT_ACTIVE;
    end else if (s_clear_cause_command && s_active_q) begin
      s_response_d.response = WDG_RSP_CAUSE_BUSY;
    end
  end

  assign s_response_bits_d = s_response_d;
  assign response_o        = wdg_response_t'(s_response_bits_q);
  assign command_ready_o   = !s_response_pending_q;
  assign response_valid_o  = s_response_pending_q;

  always_comb begin
    s_response_pending_d = s_response_pending_q;
    if (s_command_accept) begin
      s_response_pending_d = 1'b1;
    end else if (s_response_pending_q && response_ready_i) begin
      s_response_pending_d = 1'b0;
    end
  end

  dffr #(
      .DATA_WIDTH(1)
  ) u_response_pending_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_response_pending_d),
      .dat_o  (s_response_pending_q)
  );

  dffer #(
      .DATA_WIDTH($bits(wdg_response_t))
  ) u_response_dffer (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .en_i   (s_command_accept),
      .dat_i  (s_response_bits_d),
      .dat_o  (s_response_bits_q)
  );

  dffr #(1) u_active_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_active_d),
      .dat_o  (s_active_q)
  );
  dffr #(1) u_warning_active_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_warning_active_d),
      .dat_o  (s_warning_active_q)
  );
  dffr #(3) u_reset_cause_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_reset_cause_d),
      .dat_o  (s_reset_cause_q)
  );
  dffr #(20) u_prescale_config_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_prescale_d),
      .dat_o  (s_prescale_q)
  );
  dffr #(32) u_timeout_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_timeout_d),
      .dat_o  (s_timeout_q)
  );
  dffr #(32) u_window_min_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_window_min_d),
      .dat_o  (s_window_min_q)
  );
  dffr #(32) u_early_warning_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_early_warning_d),
      .dat_o  (s_early_warning_q)
  );
  dffr #(3) u_config_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_config_d),
      .dat_o  (s_config_q)
  );
  dffr #(32) u_reset_count_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_reset_count_d),
      .dat_o  (s_reset_count_q)
  );
  dffr #(
      .DATA_WIDTH(RESET_PULSE_WIDTH)
  ) u_reset_pulse_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_reset_pulse_d),
      .dat_o  (s_reset_pulse_q)
  );

  assign active_o         = s_active_q;
  assign window_open_o    = s_active_q && (!s_config_q[0] || s_service_in_window);
  assign warning_active_o = s_warning_active_q;
  assign reset_cause_o    = s_reset_cause_q;
  assign reset_req_o      = s_reset_pulse_q != 0;

  logic unused_signals;
  assign unused_signals = s_start_command ^ s_snapshot_command ^ s_prescale_overflow ^
      s_watchdog_overflow;

endmodule
