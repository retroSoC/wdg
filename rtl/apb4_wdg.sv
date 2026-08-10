// Copyright (c) 2023-2026 Yuchi Miao <miaoyuchi@ict.ac.cn>
// SPDX-License-Identifier: MulanPSL-2.0

module apb4_wdg #(
    parameter logic [31:0] WDG_CLOCK_HZ       = 32'd32_768,
    parameter int          RESET_PULSE_CYCLES = 8
) (
    apb4_if.slave apb4,
    wdg_if.dut    wdg
);

  import wdg_pkg::*;

  wdg_command_t        s_command_apb;
  wdg_command_t        s_command_wdg;
  wdg_response_t       s_response_wdg;
  wdg_response_t       s_response_apb;
  logic                s_command_valid_apb;
  logic                s_command_ready_apb;
  logic                s_command_valid_wdg;
  logic                s_command_ready_wdg;
  logic                s_response_valid_wdg;
  logic                s_response_ready_wdg;
  logic                s_response_valid_apb;
  logic                s_response_ready_apb;
  logic                s_debug_halted_wdg;
  logic                s_active_wdg;
  logic                s_window_open_wdg;
  logic                s_warning_active_wdg;
  logic                s_debug_frozen_wdg;
  logic          [2:0] s_reset_cause_wdg;
  logic                s_active_apb;
  logic                s_window_open_apb;
  logic                s_warning_active_apb;
  logic                s_debug_frozen_apb;
  logic          [2:0] s_reset_cause_apb;

  wdg_reg #(
      .WDG_CLOCK_HZ(WDG_CLOCK_HZ)
  ) u_wdg_reg (
      .clk_i           (apb4.pclk),
      .rst_n_i         (apb4.presetn),
      .paddr_i         (apb4.paddr[11:0]),
      .psel_i          (apb4.psel),
      .penable_i       (apb4.penable),
      .pwrite_i        (apb4.pwrite),
      .pwdata_i        (apb4.pwdata),
      .pstrb_i         (apb4.pstrb),
      .pready_o        (apb4.pready),
      .prdata_o        (apb4.prdata),
      .pslverr_o       (apb4.pslverr),
      .command_valid_o (s_command_valid_apb),
      .command_ready_i (s_command_ready_apb),
      .command_o       (s_command_apb),
      .response_valid_i(s_response_valid_apb),
      .response_ready_o(s_response_ready_apb),
      .response_i      (s_response_apb),
      .active_i        (s_active_apb),
      .window_open_i   (s_window_open_apb),
      .warning_active_i(s_warning_active_apb),
      .debug_frozen_i  (s_debug_frozen_apb),
      .reset_cause_i   (s_reset_cause_apb),
      .irq_o           (wdg.irq_o)
  );

  async_reqack #(
      .DATA_WIDTH ($bits(wdg_command_t)),
      .SYNC_STAGES(2)
  ) u_command_mailbox (
      .src_clk_i  (apb4.pclk),
      .src_rst_n_i(apb4.presetn),
      .src_valid_i(s_command_valid_apb),
      .src_ready_o(s_command_ready_apb),
      .src_data_i (s_command_apb),
      .dst_clk_i  (wdg.wdg_clk_i),
      .dst_rst_n_i(wdg.wdg_rst_n_i),
      .dst_valid_o(s_command_valid_wdg),
      .dst_ready_i(s_command_ready_wdg),
      .dst_data_o (s_command_wdg)
  );

  async_reqack #(
      .DATA_WIDTH ($bits(wdg_response_t)),
      .SYNC_STAGES(2)
  ) u_response_mailbox (
      .src_clk_i  (wdg.wdg_clk_i),
      .src_rst_n_i(wdg.wdg_rst_n_i),
      .src_valid_i(s_response_valid_wdg),
      .src_ready_o(s_response_ready_wdg),
      .src_data_i (s_response_wdg),
      .dst_clk_i  (apb4.pclk),
      .dst_rst_n_i(apb4.presetn),
      .dst_valid_o(s_response_valid_apb),
      .dst_ready_i(s_response_ready_apb),
      .dst_data_o (s_response_apb)
  );

  cdc_sync #(
      .STAGE(2)
  ) u_debug_halted_sync (
      .clk_i  (wdg.wdg_clk_i),
      .rst_n_i(wdg.wdg_rst_n_i),
      .dat_i  (wdg.debug_halted_i),
      .dat_o  (s_debug_halted_wdg)
  );

  wdg_core #(
      .RESET_PULSE_CYCLES(RESET_PULSE_CYCLES)
  ) u_wdg_core (
      .clk_i           (wdg.wdg_clk_i),
      .rst_n_i         (wdg.wdg_rst_n_i),
      .debug_halted_i  (s_debug_halted_wdg),
      .command_valid_i (s_command_valid_wdg),
      .command_ready_o (s_command_ready_wdg),
      .command_i       (s_command_wdg),
      .response_valid_o(s_response_valid_wdg),
      .response_ready_i(s_response_ready_wdg),
      .response_o      (s_response_wdg),
      .active_o        (s_active_wdg),
      .window_open_o   (s_window_open_wdg),
      .warning_active_o(s_warning_active_wdg),
      .debug_frozen_o  (s_debug_frozen_wdg),
      .reset_cause_o   (s_reset_cause_wdg),
      .reset_req_o     (wdg.reset_req_o)
  );

  cdc_sync #(
      .STAGE     (2),
      .DATA_WIDTH(4)
  ) u_status_sync (
      .clk_i  (apb4.pclk),
      .rst_n_i(apb4.presetn),
      .dat_i  ({s_debug_frozen_wdg, s_warning_active_wdg, s_window_open_wdg, s_active_wdg}),
      .dat_o  ({s_debug_frozen_apb, s_warning_active_apb, s_window_open_apb, s_active_apb})
  );

  cdc_sync #(
      .STAGE     (2),
      .DATA_WIDTH(3)
  ) u_reset_cause_sync (
      .clk_i  (apb4.pclk),
      .rst_n_i(apb4.presetn),
      .dat_i  (s_reset_cause_wdg),
      .dat_o  (s_reset_cause_apb)
  );

endmodule
