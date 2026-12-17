SIM ?= verilator
TOPLEVEL_LANG = verilog
TOPLEVEL = tpu_spad
COCOTB_TEST_MODULES = test_spad
SIM_BUILD ?= sim_build/spad
COCOTB_RESULTS_FILE ?= $(SIM_BUILD)/results.xml

.NOTPARALLEL:

COCOTB_HDL_TIMEUNIT = 1ns
COCOTB_HDL_TIMEPRECISION = 1ps

ROOT := $(abspath $(CURDIR)/../..)
PORTFOLIO := $(abspath $(ROOT)/..)
export PATH := $(PORTFOLIO)/.venv/bin:$(PORTFOLIO)/.tools/oss-cad-suite/bin:$(PATH)
export PYTHONPATH := $(CURDIR):$(PYTHONPATH)

CAP_A ?= 64
CAP_W ?= 64
CAP_ACC ?= 32
CAP_O ?= 32
export CAP_A CAP_W CAP_ACC CAP_O

VERILOG_SOURCES := $(ROOT)/rtl/memory/tpu_spad.sv

EXTRA_ARGS += -GCAP_A=$(CAP_A) -GCAP_W=$(CAP_W) -GCAP_ACC=$(CAP_ACC) -GCAP_O=$(CAP_O)

include $(shell cocotb-config --makefiles)/Makefile.sim