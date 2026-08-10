SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help
.DELETE_ON_ERROR:

ROOT           := $(abspath $(dir $(firstword $(MAKEFILE_LIST))))
COMMON_ROOT    ?= $(abspath $(ROOT)/../common)
BUILD_DIR      ?= $(ROOT)/build
IVERILOG       ?= iverilog
VVP            ?= vvp
VERILATOR      ?= verilator
VERIBLE_FORMAT ?= verible-verilog-format
CLANG_FORMAT   ?= clang-format-14
HOST_CC        ?= cc
PYTHON         ?= python3
SBY            ?= sby
SV2V           ?= sv2v

RTL_SRCS := rtl/wdg_pkg.sv rtl/wdg_if.sv rtl/wdg_core.sv rtl/wdg_reg.sv rtl/apb4_wdg.sv
RTL_HDRS := rtl/wdg_define.svh
C_SRCS   := sw/src/wdg.c sw/tests/test_wdg.c
C_HDRS   := sw/include/wdg.h sw/include/wdg_regs.h

COMMON_APB       := $(COMMON_ROOT)/rtl/interface/apb4_if.sv
COMMON_REGISTER  := $(COMMON_ROOT)/rtl/utils/register.sv
COMMON_COUNTER   := $(COMMON_ROOT)/rtl/clkrst/counter.sv
COMMON_RST_SYNC  := $(COMMON_ROOT)/rtl/clkrst/rst_sync.sv
COMMON_CDC_SYNC  := $(COMMON_ROOT)/rtl/cdc/cdc_sync.sv
COMMON_CDC_RESET := $(COMMON_ROOT)/rtl/cdc/cdc_rst_ctrlr.sv
COMMON_CDC_FIFO  := $(COMMON_ROOT)/rtl/cdc/cdc_fifo.sv
COMMON_REQACK    := $(COMMON_ROOT)/rtl/cdc/async_reqack.sv
COMMON_SRCS      := $(COMMON_APB) $(COMMON_REGISTER) $(COMMON_COUNTER) $(COMMON_RST_SYNC) \
                    $(COMMON_CDC_SYNC) $(COMMON_CDC_RESET) $(COMMON_CDC_FIFO) $(COMMON_REQACK)
IVERILOG_SRC     := $(BUILD_DIR)/iverilog/wdg_tb.v
IVERILOG_OUT     := $(BUILD_DIR)/iverilog/wdg_tb.vvp
VERILATOR_DIR    := $(BUILD_DIR)/verilator
HOST_TEST        := $(BUILD_DIR)/host/test_wdg

.PHONY: help doctor format format-check register-check lint test test-iverilog \
	test-verilator test-host synth formal clean

help:
	@printf '%s\n' \
	  'wdg targets:' \
	  '  doctor          verify required tools and Common checkout' \
	  '  format-check    verify SystemVerilog and C formatting' \
	  '  register-check  compare hand-written RTL and C definitions' \
	  '  lint            run Verilator lint on the APB4 wrapper' \
	  '  test            run Icarus, Verilator, and host C tests' \
	  '  synth           synthesize the independent-clock WDG core' \
	  '  formal          prove WDG core safety properties with SBY/Bitwuzla'

doctor:
	@for tool in $(IVERILOG) $(VVP) $(VERILATOR) $(VERIBLE_FORMAT) $(CLANG_FORMAT) \
		$(HOST_CC) $(PYTHON) yosys $(SBY) $(SV2V) bitwuzla; do \
		command -v $$tool >/dev/null || { echo "missing tool: $$tool" >&2; exit 1; }; \
	done
	@test -f $(COMMON_APB) || { echo "missing Common checkout: $(COMMON_ROOT)" >&2; exit 1; }

format:
	$(VERIBLE_FORMAT) --flagfile=$(ROOT)/.verible-format --inplace $(RTL_SRCS) $(RTL_HDRS) \
		dv/unit/apb4_wdg_tb.sv formal/wdg_formal.sv
	$(CLANG_FORMAT) -i $(C_SRCS) $(C_HDRS)

format-check:
	@set -e; for file in $(RTL_SRCS) $(RTL_HDRS) dv/unit/apb4_wdg_tb.sv \
		formal/wdg_formal.sv; do \
		tmp=$$(mktemp); $(VERIBLE_FORMAT) --flagfile=$(ROOT)/.verible-format $$file > $$tmp; \
		cmp -s $$file $$tmp || { echo "SystemVerilog format mismatch: $$file" >&2; \
		rm -f $$tmp; exit 1; }; rm -f $$tmp; \
	done
	@set -e; for file in $(C_SRCS) $(C_HDRS); do \
		tmp=$$(mktemp); $(CLANG_FORMAT) $$file > $$tmp; cmp -s $$file $$tmp || { \
			echo "C format mismatch: $$file" >&2; rm -f $$tmp; exit 1; }; rm -f $$tmp; \
	done

register-check:
	$(PYTHON) scripts/check_register_parity.py

lint:
	$(VERILATOR) --lint-only --timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-GENUNNAMED \
		-Wno-UNDRIVEN -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
		--top-module apb4_wdg -DSV_ASSRT_DISABLE -Irtl -I$(COMMON_ROOT)/rtl \
		-I$(COMMON_ROOT)/rtl/interface $(COMMON_SRCS) $(RTL_SRCS)

$(IVERILOG_SRC): $(COMMON_SRCS) $(RTL_SRCS) $(RTL_HDRS) dv/unit/apb4_wdg_tb.sv
	@mkdir -p $(@D)
	$(SV2V) -DSV_ASSRT_DISABLE -Irtl -I$(COMMON_ROOT)/rtl $(COMMON_SRCS) $(RTL_SRCS) \
		dv/unit/apb4_wdg_tb.sv --write=$@

$(IVERILOG_OUT): $(IVERILOG_SRC)
	$(IVERILOG) -g2012 -s apb4_wdg_tb -o $@ $<

test-iverilog: $(IVERILOG_OUT)
	$(VVP) $(IVERILOG_OUT) | tee $(BUILD_DIR)/iverilog/test.log
	@grep -q APB4_WDG_TEST_PASS $(BUILD_DIR)/iverilog/test.log

test-verilator:
	@mkdir -p $(VERILATOR_DIR) $(BUILD_DIR)/ccache-tmp $(BUILD_DIR)/tmp
	CCACHE_DISABLE=1 CCACHE_TEMPDIR=$(BUILD_DIR)/ccache-tmp TMPDIR=$(BUILD_DIR)/tmp \
	$(VERILATOR) --binary --timing -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-GENUNNAMED \
		-Wno-TIMESCALEMOD -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -DSV_ASSRT_DISABLE \
		--Mdir $(VERILATOR_DIR) --top-module apb4_wdg_tb -Irtl -I$(COMMON_ROOT)/rtl \
		$(COMMON_SRCS) $(RTL_SRCS) dv/unit/apb4_wdg_tb.sv
	$(VERILATOR_DIR)/Vapb4_wdg_tb | tee $(VERILATOR_DIR)/test.log
	@grep -q APB4_WDG_TEST_PASS $(VERILATOR_DIR)/test.log

$(HOST_TEST): $(C_SRCS) $(C_HDRS)
	@mkdir -p $(@D)
	$(HOST_CC) -std=c11 -Wall -Wextra -Werror -pedantic -Isw/include $(C_SRCS) -o $@

test-host: $(HOST_TEST)
	$(HOST_TEST)

test: test-iverilog test-verilator test-host

synth:
	@mkdir -p $(BUILD_DIR)/synth
	$(SV2V) --top wdg_core -DSV_ASSRT_DISABLE -Irtl -I$(COMMON_ROOT)/rtl \
		$(COMMON_REGISTER) $(COMMON_COUNTER) rtl/wdg_pkg.sv rtl/wdg_core.sv \
		--write=$(BUILD_DIR)/synth/wdg_core.v
	yosys -p 'read_verilog $(BUILD_DIR)/synth/wdg_core.v; hierarchy -top wdg_core; proc; opt; check; stat' \
		| tee $(BUILD_DIR)/synth/yosys.log

formal:
	@mkdir -p $(BUILD_DIR)/formal-src
	$(SV2V) --top wdg_formal -DFORMAL -DSV_ASSRT_DISABLE -Irtl -I$(COMMON_ROOT)/rtl \
		$(COMMON_REGISTER) $(COMMON_COUNTER) rtl/wdg_pkg.sv rtl/wdg_core.sv \
		formal/wdg_formal.sv --write=$(BUILD_DIR)/formal-src/wdg_formal.v
	$(SBY) -f -d $(BUILD_DIR)/formal formal/wdg.sby

clean:
	rm -rf $(BUILD_DIR)
