SIM ?= verilator
TOPLEVEL_LANG ?= verilog
COCOTB_TEST_MODULES ?= test_mxu
TOPLEVEL ?= tpu_pe
COCOTB_RESULTS_FILE ?= $(SIM_BUILD)/results.xml

# Finish cocotb's old-results cleanup before starting regression.
.NOTPARALLEL:

COCOTB_HDL_TIMEUNIT = 1ns
COCOTB_HDL_TIMEPRECISION = 1ps

ROOT := $(abspath $(CURDIR)/../..)
PORTFOLIO := $(abspath $(ROOT)/..)
export PATH := $(PORTFOLIO)/.venv/bin:$(PORTFOLIO)/.tools/oss-cad-suite/bin:$(PATH)
export PYTHONPATH := $(ROOT):$(CURDIR):$(PYTHONPATH)
export G1_DUT
export G1_R
export G1_C

VERILOG_SOURCES := \
  $(ROOT)/rtl/mxu/tpu_pe.sv \
  $(ROOT)/rtl/mxu/tpu_skew.sv \
  $(ROOT)/rtl/mxu/tpu_mxu.sv

ifneq ($(TOPLEVEL),tpu_pe)
  EXTRA_ARGS += -GR=$(G1_R) -GC=$(G1_C)
endif

include $(shell cocotb-config --makefiles)/Makefile.sim
