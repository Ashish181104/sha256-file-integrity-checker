# cocotb + Icarus Verilog regression for sha256_file_integrity_top
#   make                          # default parameters
#   make PRECOMPUTE=0             # baseline round
#   make BUF_RAM_STYLE=block ROM_STYLE=block
#   make LEN_W=8                  # exercises the length-limit test
SIM            ?= icarus
TOPLEVEL_LANG  ?= verilog
PRECOMPUTE     ?= 1
BUF_RAM_STYLE  ?= distributed
ROM_STYLE      ?= distributed
LEN_W          ?= 32
export LEN_W

RTL_DIR := $(abspath ../../rtl)
VERILOG_SOURCES := $(wildcard $(RTL_DIR)/*.v)
COCOTB_TOPLEVEL := sha256_file_integrity_top
COCOTB_TEST_MODULES := test_sha256_top
COMPILE_ARGS += -P sha256_file_integrity_top.PRECOMPUTE=$(PRECOMPUTE) \
                -P sha256_file_integrity_top.BUF_RAM_STYLE=\"$(BUF_RAM_STYLE)\" \
                -P sha256_file_integrity_top.ROM_STYLE=\"$(ROM_STYLE)\" \
                -P sha256_file_integrity_top.LEN_W=$(LEN_W)

include $(shell cocotb-config --makefiles)/Makefile.sim
