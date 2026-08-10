// Copyright (c) 2023-2026 Yuchi Miao <miaoyuchi@ict.ac.cn>
// SPDX-License-Identifier: MulanPSL-2.0

`include "wdg_define.svh"

module wdg_reg #(
    parameter logic [31:0] WDG_CLOCK_HZ = 32'd32_768
) (
    // verilog_format: off
    input  logic                     clk_i,
    input  logic                     rst_n_i,
    input  logic [11:0]              paddr_i,
    input  logic                     psel_i,
    input  logic                     penable_i,
    input  logic                     pwrite_i,
    input  logic [31:0]              pwdata_i,
    input  logic [ 3:0]              pstrb_i,
    output logic                     pready_o,
    output logic [31:0]              prdata_o,
    output logic                     pslverr_o,
    output logic                     command_valid_o,
    input  logic                     command_ready_i,
    output wdg_pkg::wdg_command_t    command_o,
    input  logic                     response_valid_i,
    output logic                     response_ready_o,
    input  wdg_pkg::wdg_response_t   response_i,
    input  logic                     active_i,
    input  logic                     window_open_i,
    input  logic                     warning_active_i,
    input  logic                     debug_frozen_i,
    input  logic [2:0]               reset_cause_i,
    output logic                     irq_o
    // verilog_format: on
);

  import wdg_pkg::*;

  localparam logic [31:0] CAPABILITY_VALUE = {
    `WDG_ABI_VERSION, 8'h00, 8'h00, `WDG_CAPABILITY_FEATURES
  };

  logic        s_transfer;
  logic        s_read;
  logic        s_write;
  logic        s_read_mapped;
  logic        s_write_mapped;
  logic        s_write_value_valid;
  logic        s_config_write;
  logic        s_ctrl_write;
  logic        s_service_write;
  logic        s_service_first_key;
  logic        s_command_request;
  logic        s_command_accept;
  logic        s_start_request;
  logic        s_snapshot_request;
  logic        s_clear_cause_request;
  logic        s_config_valid;
  logic [31:0] s_prescale_merged;
  logic [31:0] s_timeout_merged;
  logic [31:0] s_window_min_merged;
  logic [31:0] s_early_warning_merged;
  logic [31:0] s_config_merged;
  logic [31:0] s_intr_enable_merged;

  logic [19:0] s_prescale_d, s_prescale_q;
  logic [31:0] s_timeout_d, s_timeout_q;
  logic [31:0] s_window_min_d, s_window_min_q;
  logic [31:0] s_early_warning_d, s_early_warning_q;
  logic [2:0] s_config_d, s_config_q;
  logic s_config_lock_d, s_config_lock_q;
  logic s_service_armed_d, s_service_armed_q;
  logic s_command_busy_d, s_command_busy_q;
  logic s_command_done_d, s_command_done_q;
  logic s_command_error_d, s_command_error_q;
  logic [2:0] s_last_opcode_d, s_last_opcode_q;
  logic [2:0] s_last_response_d, s_last_response_q;
  logic [31:0] s_count_snapshot_d, s_count_snapshot_q;
  logic [31:0] s_reset_count_snapshot_d, s_reset_count_snapshot_q;
  logic s_intr_state_d, s_intr_state_q;
  logic s_intr_enable_d, s_intr_enable_q;

  function automatic logic [31:0] merge_bytes(input logic [31:0] current, input logic [31:0] value,
                                              input logic [3:0] strobe);
    logic [31:0] merged;
    merged = current;
    for (int byte_index = 0; byte_index < 4; byte_index++) begin
      if (strobe[byte_index]) begin
        merged[byte_index*8+:8] = value[byte_index*8+:8];
      end
    end
    return merged;
  endfunction

  assign s_transfer = psel_i && penable_i;
  assign s_read = s_transfer && !pwrite_i;
  assign s_write = s_transfer && pwrite_i;
  assign pready_o = 1'b1;

  assign s_prescale_merged = merge_bytes({12'h000, s_prescale_q}, pwdata_i, pstrb_i);
  assign s_timeout_merged = merge_bytes(s_timeout_q, pwdata_i, pstrb_i);
  assign s_window_min_merged = merge_bytes(s_window_min_q, pwdata_i, pstrb_i);
  assign s_early_warning_merged = merge_bytes(s_early_warning_q, pwdata_i, pstrb_i);
  assign s_config_merged = merge_bytes({29'h0, s_config_q}, pwdata_i, pstrb_i);
  assign s_intr_enable_merged = merge_bytes({31'h0, s_intr_enable_q}, pwdata_i, pstrb_i);

  assign s_config_valid = (s_timeout_q >= 32'd2) &&
      (!s_config_q[0] || ((s_window_min_q != 0) && (s_window_min_q < s_timeout_q))) &&
      (!s_config_q[1] || ((s_early_warning_q != 0) &&
                          (s_early_warning_q < s_timeout_q)));

  always_comb begin
    s_read_mapped = 1'b1;
    unique case (paddr_i)
      `WDG_STATUS_OFFSET,
      `WDG_PRESCALE_OFFSET,
      `WDG_TIMEOUT_OFFSET,
      `WDG_WINDOW_MIN_OFFSET,
      `WDG_EARLY_WARNING_OFFSET,
      `WDG_CONFIG_OFFSET,
      `WDG_CONFIG_LOCK_OFFSET,
      `WDG_COMMAND_STATUS_OFFSET,
      `WDG_COUNT_SNAPSHOT_OFFSET,
      `WDG_EVENT_RAW_OFFSET,
      `WDG_INTR_STATE_OFFSET,
      `WDG_INTR_ENABLE_OFFSET,
      `WDG_RESET_CAUSE_OFFSET,
      `WDG_RESET_COUNT_SNAPSHOT_OFFSET,
      `WDG_CLOCK_HZ_OFFSET,
      `WDG_IP_ID_OFFSET,
      `WDG_IP_VERSION_OFFSET,
      `WDG_CAPABILITY_OFFSET: begin
      end
      default: s_read_mapped = 1'b0;
    endcase
  end

  always_comb begin
    s_write_mapped      = 1'b1;
    s_write_value_valid = |pstrb_i;
    s_config_write      = 1'b0;
    unique case (paddr_i)
      `WDG_CTRL_OFFSET: begin
        s_write_value_valid = (pstrb_i == 4'hF) &&
            ((pwdata_i == `WDG_CTRL_START_MASK) ||
             (pwdata_i == `WDG_CTRL_SNAPSHOT_MASK) ||
             (pwdata_i == `WDG_CTRL_CLEAR_CAUSE_MASK)) && !s_command_busy_q &&
            command_ready_i;
        if (pwdata_i == `WDG_CTRL_START_MASK) begin
          s_write_value_valid = s_write_value_valid && !active_i && s_config_valid;
        end else if (pwdata_i == `WDG_CTRL_CLEAR_CAUSE_MASK) begin
          s_write_value_valid = s_write_value_valid && !active_i;
        end
      end
      `WDG_PRESCALE_OFFSET: begin
        s_config_write = 1'b1;
        s_write_value_valid = s_write_value_valid &&
            ((s_prescale_merged & ~`WDG_PRESCALE_VALID_MASK) == 0);
      end
      `WDG_TIMEOUT_OFFSET, `WDG_WINDOW_MIN_OFFSET, `WDG_EARLY_WARNING_OFFSET: begin
        s_config_write = 1'b1;
      end
      `WDG_CONFIG_OFFSET: begin
        s_config_write = 1'b1;
        s_write_value_valid = s_write_value_valid &&
            ((s_config_merged & ~`WDG_CONFIG_VALID_MASK) == 0);
      end
      `WDG_CONFIG_LOCK_OFFSET: begin
        s_write_value_valid = !active_i && !s_config_lock_q && pstrb_i[0] &&
            ((pwdata_i & ~`WDG_CONFIG_LOCK_MASK) == 0) &&
            ((pwdata_i & `WDG_CONFIG_LOCK_MASK) != 0);
      end
      `WDG_SERVICE_OFFSET: begin
        s_write_value_valid = active_i && !s_command_busy_q && command_ready_i && (pstrb_i == 4'hF);
      end
      `WDG_COMMAND_STATUS_OFFSET: begin
        s_write_value_valid = pstrb_i[0] && ((pwdata_i & ~`WDG_COMMAND_STATUS_W1C_MASK) == 0);
      end
      `WDG_INTR_STATE_OFFSET: begin
        s_write_value_valid = pstrb_i[0] && ((pwdata_i & ~`WDG_INTR_VALID_MASK) == 0);
      end
      `WDG_INTR_ENABLE_OFFSET: begin
        s_write_value_valid = s_write_value_valid &&
            ((s_intr_enable_merged & ~`WDG_INTR_VALID_MASK) == 0);
      end
      `WDG_INTR_TEST_OFFSET: begin
        s_write_value_valid = pstrb_i[0] && ((pwdata_i & ~`WDG_INTR_VALID_MASK) == 0);
      end
      default: s_write_mapped = 1'b0;
    endcase

    if (s_config_write && (active_i || s_config_lock_q || s_command_busy_q)) begin
      s_write_value_valid = 1'b0;
    end
  end

  assign s_ctrl_write = s_write && (paddr_i == `WDG_CTRL_OFFSET) && s_write_value_valid &&
      (paddr_i[1:0] == 2'b00);
  assign s_service_write = s_write && (paddr_i == `WDG_SERVICE_OFFSET) &&
      s_write_value_valid && (paddr_i[1:0] == 2'b00);
  assign s_service_first_key = s_service_write && !s_service_armed_q &&
      (pwdata_i == `WDG_SERVICE_KEY0_VALUE);
  assign s_start_request = s_ctrl_write && (pwdata_i == `WDG_CTRL_START_MASK);
  assign s_snapshot_request = s_ctrl_write && (pwdata_i == `WDG_CTRL_SNAPSHOT_MASK);
  assign s_clear_cause_request = s_ctrl_write && (pwdata_i == `WDG_CTRL_CLEAR_CAUSE_MASK);
  assign s_command_request = s_start_request || s_snapshot_request || s_clear_cause_request ||
      (s_service_write && !s_service_first_key);
  assign s_command_accept = s_command_request && command_ready_i && !s_command_busy_q;
  assign command_valid_o = s_command_accept;
  assign response_ready_o = 1'b1;

  always_comb begin
    command_o               = '0;
    command_o.prescale      = s_prescale_q;
    command_o.timeout       = s_timeout_q;
    command_o.window_min    = s_window_min_q;
    command_o.early_warning = s_early_warning_q;
    command_o.config_bits   = s_config_q;
    if (s_start_request) begin
      command_o.opcode = WDG_CMD_START;
    end else if (s_snapshot_request) begin
      command_o.opcode = WDG_CMD_SNAPSHOT;
    end else if (s_clear_cause_request) begin
      command_o.opcode = WDG_CMD_CLEAR_CAUSE;
    end else if (s_service_armed_q && (pwdata_i == `WDG_SERVICE_KEY1_VALUE)) begin
      command_o.opcode = WDG_CMD_SERVICE;
    end else begin
      command_o.opcode = WDG_CMD_BAD_SERVICE;
    end
  end

  assign pslverr_o = s_transfer && ((paddr_i[1:0] != 2'b00) ||
      (pwrite_i ? (!s_write_mapped || !s_write_value_valid) : !s_read_mapped));

  always_comb begin
    prdata_o = '0;
    if (s_read && s_read_mapped && (paddr_i[1:0] == 2'b00)) begin
      unique case (paddr_i)
        `WDG_STATUS_OFFSET: begin
          prdata_o = {
            24'h000000,
            s_command_error_q,
            s_command_done_q,
            s_command_busy_q,
            debug_frozen_i,
            warning_active_i,
            window_open_i,
            s_config_lock_q,
            active_i
          };
        end
        `WDG_PRESCALE_OFFSET:             prdata_o = {12'h000, s_prescale_q};
        `WDG_TIMEOUT_OFFSET:              prdata_o = s_timeout_q;
        `WDG_WINDOW_MIN_OFFSET:           prdata_o = s_window_min_q;
        `WDG_EARLY_WARNING_OFFSET:        prdata_o = s_early_warning_q;
        `WDG_CONFIG_OFFSET:               prdata_o = {29'h0, s_config_q};
        `WDG_CONFIG_LOCK_OFFSET:          prdata_o = {31'h0, s_config_lock_q};
        `WDG_COMMAND_STATUS_OFFSET: begin
          prdata_o = {
            24'h000000, s_last_response_q, s_last_opcode_q, s_command_error_q, s_command_done_q
          };
        end
        `WDG_COUNT_SNAPSHOT_OFFSET:       prdata_o = s_count_snapshot_q;
        `WDG_EVENT_RAW_OFFSET:            prdata_o = {31'h0, warning_active_i};
        `WDG_INTR_STATE_OFFSET:           prdata_o = {31'h0, s_intr_state_q};
        `WDG_INTR_ENABLE_OFFSET:          prdata_o = {31'h0, s_intr_enable_q};
        `WDG_RESET_CAUSE_OFFSET:          prdata_o = {29'h0, reset_cause_i};
        `WDG_RESET_COUNT_SNAPSHOT_OFFSET: prdata_o = s_reset_count_snapshot_q;
        `WDG_CLOCK_HZ_OFFSET:             prdata_o = WDG_CLOCK_HZ;
        `WDG_IP_ID_OFFSET:                prdata_o = `WDG_IP_ID_VALUE;
        `WDG_IP_VERSION_OFFSET:           prdata_o = `WDG_IP_VERSION_VALUE;
        `WDG_CAPABILITY_OFFSET:           prdata_o = CAPABILITY_VALUE;
        default:                          prdata_o = '0;
      endcase
    end
  end

  always_comb begin
    s_prescale_d             = s_prescale_q;
    s_timeout_d              = s_timeout_q;
    s_window_min_d           = s_window_min_q;
    s_early_warning_d        = s_early_warning_q;
    s_config_d               = s_config_q;
    s_config_lock_d          = s_config_lock_q;
    s_service_armed_d        = s_service_armed_q;
    s_command_busy_d         = s_command_busy_q;
    s_command_done_d         = s_command_done_q;
    s_command_error_d        = s_command_error_q;
    s_last_opcode_d          = s_last_opcode_q;
    s_last_response_d        = s_last_response_q;
    s_count_snapshot_d       = s_count_snapshot_q;
    s_reset_count_snapshot_d = s_reset_count_snapshot_q;
    s_intr_state_d           = s_intr_state_q;
    s_intr_enable_d          = s_intr_enable_q;

    if (s_write && s_write_mapped && s_write_value_valid && (paddr_i[1:0] == 2'b00)) begin
      unique case (paddr_i)
        `WDG_PRESCALE_OFFSET:      s_prescale_d = s_prescale_merged[19:0];
        `WDG_TIMEOUT_OFFSET:       s_timeout_d = s_timeout_merged;
        `WDG_WINDOW_MIN_OFFSET:    s_window_min_d = s_window_min_merged;
        `WDG_EARLY_WARNING_OFFSET: s_early_warning_d = s_early_warning_merged;
        `WDG_CONFIG_OFFSET:        s_config_d = s_config_merged[2:0];
        `WDG_CONFIG_LOCK_OFFSET:   s_config_lock_d = 1'b1;
        `WDG_SERVICE_OFFSET: begin
          if (s_service_first_key) begin
            s_service_armed_d = 1'b1;
          end else begin
            s_service_armed_d = 1'b0;
          end
        end
        `WDG_COMMAND_STATUS_OFFSET: begin
          if (pwdata_i[0] && pstrb_i[0]) begin
            s_command_done_d = 1'b0;
          end
          if (pwdata_i[1] && pstrb_i[0]) begin
            s_command_error_d = 1'b0;
          end
        end
        `WDG_INTR_STATE_OFFSET: begin
          if (pwdata_i[0] && pstrb_i[0]) begin
            s_intr_state_d = 1'b0;
          end
        end
        `WDG_INTR_ENABLE_OFFSET:   s_intr_enable_d = s_intr_enable_merged[0];
        `WDG_INTR_TEST_OFFSET: begin
          if (pwdata_i[0] && pstrb_i[0]) begin
            s_intr_state_d = 1'b1;
          end
        end
        default: begin
        end
      endcase
    end

    if (s_service_armed_q && s_write && (paddr_i != `WDG_SERVICE_OFFSET)) begin
      s_service_armed_d = 1'b0;
    end

    if (s_command_accept) begin
      s_command_busy_d  = 1'b1;
      s_command_done_d  = 1'b0;
      s_command_error_d = 1'b0;
      if (s_start_request) begin
        s_config_lock_d = 1'b1;
      end
    end

    if (response_valid_i) begin
      s_command_busy_d  = 1'b0;
      s_command_done_d  = 1'b1;
      s_command_error_d = response_i.response != WDG_RSP_OK;
      s_last_opcode_d   = response_i.opcode;
      s_last_response_d = response_i.response;
      if (response_i.opcode == WDG_CMD_SNAPSHOT) begin
        s_count_snapshot_d       = response_i.count;
        s_reset_count_snapshot_d = response_i.reset_count;
      end
    end

    if (warning_active_i) begin
      s_intr_state_d = 1'b1;
    end
  end

  dffr #(20) u_prescale_dffr (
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
  dffr #(1) u_config_lock_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_config_lock_d),
      .dat_o  (s_config_lock_q)
  );
  dffr #(1) u_service_armed_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_service_armed_d),
      .dat_o  (s_service_armed_q)
  );
  dffr #(1) u_command_busy_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_command_busy_d),
      .dat_o  (s_command_busy_q)
  );
  dffr #(1) u_command_done_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_command_done_d),
      .dat_o  (s_command_done_q)
  );
  dffr #(1) u_command_error_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_command_error_d),
      .dat_o  (s_command_error_q)
  );
  dffr #(3) u_last_opcode_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_last_opcode_d),
      .dat_o  (s_last_opcode_q)
  );
  dffr #(3) u_last_response_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_last_response_d),
      .dat_o  (s_last_response_q)
  );
  dffr #(32) u_count_snapshot_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_count_snapshot_d),
      .dat_o  (s_count_snapshot_q)
  );
  dffr #(32) u_reset_count_snapshot_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_reset_count_snapshot_d),
      .dat_o  (s_reset_count_snapshot_q)
  );
  dffr #(1) u_intr_state_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_intr_state_d),
      .dat_o  (s_intr_state_q)
  );
  dffr #(1) u_intr_enable_dffr (
      .clk_i  (clk_i),
      .rst_n_i(rst_n_i),
      .dat_i  (s_intr_enable_d),
      .dat_o  (s_intr_enable_q)
  );

  assign irq_o = s_intr_state_q && s_intr_enable_q;

endmodule
