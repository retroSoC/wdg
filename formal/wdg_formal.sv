// Copyright (c) 2023-2026 Yuchi Miao <miaoyuchi@ict.ac.cn>
// SPDX-License-Identifier: MulanPSL-2.0

module wdg_formal;

  import wdg_pkg::*;

  (* gclk *)logic                                     clk;
  (* anyseq *)logic                                     rst_n;
  (* anyseq *)logic                                     debug_halted;
  (* anyseq *)logic                                     command_valid;
  (* anyseq *)logic          [$bits(wdg_command_t)-1:0] command_bits;

  wdg_command_t                             command;
  wdg_response_t                            response;
  logic                                     command_ready;
  logic                                     response_valid;
  logic                                     active;
  logic                                     window_open;
  logic                                     warning_active;
  logic                                     debug_frozen;
  logic          [                     2:0] reset_cause;
  logic                                     reset_req;
  logic                                     f_past_valid;

  assign command = wdg_command_t'(command_bits);

  wdg_core #(
      .RESET_PULSE_CYCLES(4)
  ) u_dut (
      .clk_i           (clk),
      .rst_n_i         (rst_n),
      .debug_halted_i  (debug_halted),
      .command_valid_i (command_valid),
      .command_ready_o (command_ready),
      .command_i       (command),
      .response_valid_o(response_valid),
      .response_ready_i(1'b1),
      .response_o      (response),
      .active_o        (active),
      .window_open_o   (window_open),
      .warning_active_o(warning_active),
      .debug_frozen_o  (debug_frozen),
      .reset_cause_o   (reset_cause),
      .reset_req_o     (reset_req)
  );

  initial begin
    f_past_valid = 1'b0;
    assume (!rst_n);
  end

  always @(posedge clk) begin
    f_past_valid <= 1'b1;

    if (f_past_valid && $past(command_valid && !command_ready)) begin
      assume (command_valid);
      assume (command_bits == $past(command_bits));
    end

    if (!rst_n) begin
      assert (!active);
      assert (!warning_active);
      assert (!reset_req);
      assert (reset_cause == 0);
    end

    assert (!window_open || active);
    assert (!warning_active || active);
    assert (!debug_frozen || active);
    assert (!reset_req || (!active && (reset_cause != 0)));
    if (active) begin
      assert (u_dut.s_watchdog_count < u_dut.s_timeout_q);
    end

    if (f_past_valid && rst_n && $past(rst_n && active) && active) begin
      assert (u_dut.s_prescale_q == $past(u_dut.s_prescale_q));
      assert (u_dut.s_timeout_q == $past(u_dut.s_timeout_q));
      assert (u_dut.s_window_min_q == $past(u_dut.s_window_min_q));
      assert (u_dut.s_early_warning_q == $past(u_dut.s_early_warning_q));
      assert (u_dut.s_config_q == $past(u_dut.s_config_q));
    end

    if (f_past_valid && rst_n && $past(
            rst_n && debug_frozen
        ) && !$past(
            command_valid && command_ready
        )) begin
      assert (u_dut.s_watchdog_count == $past(u_dut.s_watchdog_count));
    end

    if (f_past_valid && rst_n && $past(
            rst_n && command_valid && command_ready && active &&
                                      (command.opcode == WDG_CMD_SERVICE) && window_open
        )) begin
      assert (u_dut.s_watchdog_count == 0);
      assert (!warning_active);
    end

    if (f_past_valid && rst_n && $past(
            rst_n && command_valid && command_ready && active &&
                                      (command.opcode == WDG_CMD_BAD_SERVICE)
        )) begin
      assert (reset_req);
      assert (reset_cause[2]);
    end

    if (f_past_valid && rst_n && $past(
            rst_n && (reset_cause != 0)
        ) && !$past(
            command_valid && command_ready && !active && (command.opcode == WDG_CMD_CLEAR_CAUSE)
        )) begin
      assert ((reset_cause & $past(reset_cause)) == $past(reset_cause));
    end

    assert (!response_valid || !command_ready);
    cover (rst_n && active);
    cover (rst_n && warning_active);
    cover (rst_n && reset_req && (reset_cause != 0));
  end

endmodule
