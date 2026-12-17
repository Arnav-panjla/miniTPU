SIM ?= verilator
TOPLEVEL_LANG = verilog
TOPLEVEL = tpu_vec_top
COCOTB_TEST_MODULES = test_vec
SIM_BUILD ?= sim_build/vec
COCOTB_RESULTS_FILE ?= $(SIM_BUILD)/results.xml

.NOTPARALLEL:

COCOTB_HDL_TIMEUNIT = 1ns
COCOTB_HDL_TIMEPRECISION = 1ps

ROOT := $(abspath $(CURDIR)/../..)
PORTFOLIO := $(abspath $(ROOT)/..)
export PATH := $(PORTFOLIO)/.venv/bin:$(PORTFOLIO)/.tools/oss-cad-suite/bin:$(PATH)
export PYTHONPATH := $(ROOT):$(CURDIR):$(PYTHONPATH)

CAP_A ?= 64
CAP_W ?= 64
CAP_ACC ?= 64
CAP_O ?= 64
export CAP_A CAP_W CAP_ACC CAP_O

VERILOG_SOURCES := \
  $(ROOT)/rtl/vec/tpu_vec_top.sv \
  $(ROOT)/rtl/vec/tpu_vec.sv \
  $(ROOT)/rtl/memory/tpu_spad.sv

EXTRA_ARGS += \
  -GCAP_A=$(CAP_A) -GCAP_W=$(CAP_W) -GCAP_ACC=$(CAP_ACC) -GCAP_O=$(CAP_O)

include $(shell cocotb-config --makefiles)/Makefile.sim