// Copyright (c) 2023-2026 Yuchi Miao <miaoyuchi@ict.ac.cn>
// SPDX-License-Identifier: MulanPSL-2.0

`timescale 1ns / 1ps
`include "wdg_define.svh"

module apb4_wdg_tb;

  logic        pclk;
  logic        presetn;
  logic        wdg_clk;
  logic        wdg_rst_n;
  logic        debug_halted;
  logic [31:0] read_data;
  int          pulse_cycles;

  always #5 pclk = ~pclk;
  always #13 wdg_clk = ~wdg_clk;

  apb4_if u_apb4_if (
      .pclk   (pclk),
      .presetn(presetn)
  );

  wdg_if u_wdg_if (
      .wdg_clk_i  (wdg_clk),
      .wdg_rst_n_i(wdg_rst_n)
  );

  assign u_wdg_if.debug_halted_i = debug_halted;

  apb4_wdg #(
      .WDG_CLOCK_HZ      (32'd1_000_000),
      .RESET_PULSE_CYCLES(8)
  ) u_dut (
      .apb4(u_apb4_if),
      .wdg (u_wdg_if)
  );

  task automatic apply_full_reset;
    presetn      = 1'b0;
    wdg_rst_n    = 1'b0;
    debug_halted = 1'b0;
    repeat (4) @(negedge pclk);
    repeat (2) @(negedge wdg_clk);
    presetn   = 1'b1;
    wdg_rst_n = 1'b1;
    repeat (8) @(negedge pclk);
  endtask

  task automatic apply_apb_reset;
    presetn = 1'b0;
    repeat (4) @(negedge pclk);
    presetn = 1'b1;
    repeat (8) @(negedge pclk);
  endtask

  task automatic apb_write(input logic [11:0] addr, input logic [31:0] data,
                           input logic [3:0] strobe, input logic expect_error);
    @(negedge pclk);
    u_apb4_if.paddr   = {20'h00000, addr};
    u_apb4_if.psel    = 1'b1;
    u_apb4_if.penable = 1'b0;
    u_apb4_if.pwrite  = 1'b1;
    u_apb4_if.pwdata  = data;
    u_apb4_if.pstrb   = strobe;
    @(negedge pclk);
    u_apb4_if.penable = 1'b1;
    #1;
    if (!u_apb4_if.pready || (u_apb4_if.pslverr != expect_error)) begin
      $fatal(1, "APB write mismatch addr=%03x error=%0b", addr, u_apb4_if.pslverr);
    end
    @(negedge pclk);
    u_apb4_if.psel    = 1'b0;
    u_apb4_if.penable = 1'b0;
  endtask

  task automatic apb_read(input logic [11:0] addr, input logic expect_error,
                          output logic [31:0] data);
    @(negedge pclk);
    u_apb4_if.paddr   = {20'h00000, addr};
    u_apb4_if.psel    = 1'b1;
    u_apb4_if.penable = 1'b0;
    u_apb4_if.pwrite  = 1'b0;
    u_apb4_if.pstrb   = 4'h0;
    @(negedge pclk);
    u_apb4_if.penable = 1'b1;
    #1;
    if (!u_apb4_if.pready || (u_apb4_if.pslverr != expect_error)) begin
      $fatal(1, "APB read mismatch addr=%03x error=%0b", addr, u_apb4_if.pslverr);
    end
    data = u_apb4_if.prdata;
    @(negedge pclk);
    u_apb4_if.psel    = 1'b0;
    u_apb4_if.penable = 1'b0;
  endtask

  task automatic wait_command(input logic expect_error);
    logic [31:0] status;
    for (int poll = 0; poll < 80; poll++) begin
      apb_read(`WDG_COMMAND_STATUS_OFFSET, 1'b0, status);
      if ((status & `WDG_COMMAND_DONE_MASK) != 0) begin
        if (((status & `WDG_COMMAND_ERROR_MASK) != 0) != expect_error) begin
          $fatal(1, "command response mismatch status=%08x", status);
        end
        apb_write(`WDG_COMMAND_STATUS_OFFSET, `WDG_COMMAND_STATUS_W1C_MASK, 4'hF, 1'b0);
        return;
      end
    end
    $fatal(1, "command completion timeout");
  endtask

  task automatic configure(input logic [31:0] timeout_ticks, input logic [31:0] window_ticks,
                           input logic [31:0] warning_ticks, input logic [2:0] config_bits);
    apb_write(`WDG_PRESCALE_OFFSET, 32'd0, 4'hF, 1'b0);
    apb_write(`WDG_TIMEOUT_OFFSET, timeout_ticks, 4'hF, 1'b0);
    apb_write(`WDG_WINDOW_MIN_OFFSET, window_ticks, 4'hF, 1'b0);
    apb_write(`WDG_EARLY_WARNING_OFFSET, warning_ticks, 4'hF, 1'b0);
    apb_write(`WDG_CONFIG_OFFSET, {29'h0, config_bits}, 4'hF, 1'b0);
  endtask

  task automatic start_watchdog;
    apb_write(`WDG_CTRL_OFFSET, `WDG_CTRL_START_MASK, 4'hF, 1'b0);
    wait_command(1'b0);
    repeat (4) @(negedge pclk);
  endtask

  task automatic service_watchdog;
    apb_write(`WDG_SERVICE_OFFSET, `WDG_SERVICE_KEY0_VALUE, 4'hF, 1'b0);
    apb_write(`WDG_SERVICE_OFFSET, `WDG_SERVICE_KEY1_VALUE, 4'hF, 1'b0);
    wait_command(1'b0);
  endtask

  task automatic wait_reset_request;
    for (int cycle = 0; cycle < 100; cycle++) begin
      @(posedge wdg_clk);
      if (u_wdg_if.reset_req_o) return;
    end
    $fatal(1, "watchdog reset request timeout");
  endtask

  initial begin
    pclk              = 1'b0;
    presetn           = 1'b0;
    wdg_clk           = 1'b0;
    wdg_rst_n         = 1'b0;
    debug_halted      = 1'b0;
    u_apb4_if.paddr   = '0;
    u_apb4_if.pprot   = '0;
    u_apb4_if.psel    = 1'b0;
    u_apb4_if.penable = 1'b0;
    u_apb4_if.pwrite  = 1'b0;
    u_apb4_if.pwdata  = '0;
    u_apb4_if.pstrb   = '0;

    apply_full_reset();
    apb_read(`WDG_IP_ID_OFFSET, 1'b0, read_data);
    if (read_data != `WDG_IP_ID_VALUE) $fatal(1, "WDG ID mismatch");
    apb_read(`WDG_IP_VERSION_OFFSET, 1'b0, read_data);
    if (read_data != `WDG_IP_VERSION_VALUE) $fatal(1, "WDG version mismatch");
    apb_read(12'h005, 1'b1, read_data);
    apb_write(`WDG_CTRL_OFFSET, `WDG_CTRL_START_MASK, 4'hF, 1'b1);

    configure(32'd40, 32'd20, 32'd10, 3'b011);
    start_watchdog();
    apb_read(`WDG_STATUS_OFFSET, 1'b0, read_data);
    if ((read_data & (`WDG_STATUS_ACTIVE_MASK | `WDG_STATUS_LOCKED_MASK)) !=
        (`WDG_STATUS_ACTIVE_MASK | `WDG_STATUS_LOCKED_MASK)) begin
      $fatal(1, "watchdog did not start and lock");
    end
    apb_write(`WDG_TIMEOUT_OFFSET, 32'd80, 4'hF, 1'b1);
    service_watchdog();
    wait_reset_request();
    repeat (4) @(negedge pclk);
    apb_read(`WDG_RESET_CAUSE_OFFSET, 1'b0, read_data);
    if ((read_data & `WDG_CAUSE_EARLY_SERVICE_MASK) == 0) begin
      $fatal(1, "early service cause missing");
    end

    apply_full_reset();
    configure(32'd40, 32'd3, 32'd12, 3'b011);
    apb_write(`WDG_INTR_ENABLE_OFFSET, `WDG_INTR_WARNING_MASK, 4'hF, 1'b0);
    start_watchdog();
    for (int cycle = 0; cycle < 80 && !u_wdg_if.irq_o; cycle++) begin
      @(posedge pclk);
    end
    if (!u_wdg_if.irq_o || u_wdg_if.reset_req_o) begin
      $fatal(1, "early warning interrupt missing or late");
    end
    service_watchdog();
    repeat (6) @(negedge pclk);
    if (u_wdg_if.reset_req_o) $fatal(1, "valid service caused reset");
    apb_write(`WDG_INTR_STATE_OFFSET, `WDG_INTR_WARNING_MASK, 4'hF, 1'b0);
    repeat (6) @(negedge pclk);
    if (u_wdg_if.irq_o) $fatal(1, "warning interrupt did not clear after service");

    apply_full_reset();
    configure(32'd12, 32'd0, 32'd0, 3'b100);
    debug_halted = 1'b1;
    start_watchdog();
    repeat (30) @(posedge wdg_clk);
    if (u_wdg_if.reset_req_o) $fatal(1, "debug-frozen watchdog expired");
    apb_read(`WDG_STATUS_OFFSET, 1'b0, read_data);
    if ((read_data & `WDG_STATUS_DEBUG_FROZEN_MASK) == 0) begin
      $fatal(1, "debug-frozen status missing");
    end

    apply_full_reset();
    configure(32'd30, 32'd0, 32'd0, 3'b000);
    start_watchdog();
    apb_write(`WDG_SERVICE_OFFSET, `WDG_SERVICE_KEY0_VALUE, 4'hF, 1'b0);
    apb_write(`WDG_INTR_ENABLE_OFFSET, `WDG_INTR_WARNING_MASK, 4'hF, 1'b0);
    apb_write(`WDG_SERVICE_OFFSET, `WDG_SERVICE_KEY1_VALUE, 4'hF, 1'b0);
    wait_reset_request();
    repeat (4) @(negedge pclk);
    apb_read(`WDG_RESET_CAUSE_OFFSET, 1'b0, read_data);
    if ((read_data & `WDG_CAUSE_BAD_SERVICE_MASK) == 0) begin
      $fatal(1, "bad service cause missing");
    end

    apply_full_reset();
    configure(32'd8, 32'd0, 32'd0, 3'b000);
    start_watchdog();
    wait_reset_request();
    pulse_cycles = 0;
    while (u_wdg_if.reset_req_o) begin
      pulse_cycles++;
      @(posedge wdg_clk);
    end
    if (pulse_cycles != 8) $fatal(1, "reset pulse length mismatch: %0d", pulse_cycles);

    apply_apb_reset();
    apb_read(`WDG_RESET_CAUSE_OFFSET, 1'b0, read_data);
    if ((read_data & `WDG_CAUSE_TIMEOUT_MASK) == 0) begin
      $fatal(1, "timeout cause was not retained across APB reset");
    end
    apb_write(`WDG_CTRL_OFFSET, `WDG_CTRL_SNAPSHOT_MASK, 4'hF, 1'b0);
    wait_command(1'b0);
    apb_read(`WDG_RESET_COUNT_SNAPSHOT_OFFSET, 1'b0, read_data);
    if (read_data == 0) $fatal(1, "reset count snapshot missing");
    apb_write(`WDG_CTRL_OFFSET, `WDG_CTRL_CLEAR_CAUSE_MASK, 4'hF, 1'b0);
    wait_command(1'b0);
    repeat (6) @(negedge pclk);
    apb_read(`WDG_RESET_CAUSE_OFFSET, 1'b0, read_data);
    if (read_data != 0) $fatal(1, "reset cause did not clear");

    $display("APB4_WDG_TEST_PASS");
    $finish;
  end

endmodule
