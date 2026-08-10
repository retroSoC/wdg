// Copyright (c) 2023-2026 Yuchi Miao <miaoyuchi@ict.ac.cn>
// SPDX-License-Identifier: MulanPSL-2.0

interface wdg_if (
    input logic wdg_clk_i,
    input logic wdg_rst_n_i,
    input logic debug_halted_i
);
  logic irq_o;
  logic reset_req_o;

  modport dut(
      input wdg_clk_i,
      input wdg_rst_n_i,
      input debug_halted_i,
      output irq_o,
      output reset_req_o
  );
  modport tb(
      input wdg_clk_i,
      input wdg_rst_n_i,
      output debug_halted_i,
      input irq_o,
      input reset_req_o
  );
endinterface
