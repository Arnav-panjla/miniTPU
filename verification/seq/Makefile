SIM ?= verilator
TOPLEVEL_LANG = verilog
TOPLEVEL = tpu_seq
COCOTB_TEST_MODULES = test_seq
SIM_BUILD ?= sim_build/seq
COCOTB_RESULTS_FILE ?= $(SIM_BUILD)/results.xml

.NOTPARALLEL:

COCOTB_HDL_TIMEUNIT = 1ns
COCOTB_HDL_TIMEPRECISION = 1ps

ROOT := $(abspath $(CURDIR)/../..)
PORTFOLIO := $(abspath $(ROOT)/..)
export PATH := $(PORTFOLIO)/.venv/bin:$(PORTFOLIO)/.tools/oss-cad-suite/bin:$(PATH)
export PYTHONPATH := $(ROOT):$(CURDIR):$(PYTHONPATH)

R ?= 8
C ?= 8
CAP_A ?= 32768
CAP_W ?= 32768
CAP_ACC ?= 16384
CAP_O ?= 16384
export R C CAP_A CAP_W CAP_ACC CAP_O

VERILOG_SOURCES := \
  $(ROOT)/rtl/common/tpu_pkg.sv \
  $(ROOT)/rtl/ctrl/tpu_seq.sv

EXTRA_ARGS += -GR=$(R) -GC=$(C)
EXTRA_ARGS += -GCAP_A=$(CAP_A) -GCAP_W=$(CAP_W) -GCAP_ACC=$(CAP_ACC) -GCAP_O=$(CAP_O)

include $(shell cocotb-config --makefiles)/Makefile.sim