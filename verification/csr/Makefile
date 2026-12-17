SIM ?= verilator
TOPLEVEL_LANG = verilog
TOPLEVEL = tpu_csr
COCOTB_TEST_MODULES = test_csr
SIM_BUILD ?= sim_build/csr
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
CAP_K ?= 256
CAP_A ?= 32768
CAP_W ?= 32768
CAP_ACC ?= 16384
CAP_O ?= 16384
CAP_IMEM ?= 256
export R C CAP_K CAP_A CAP_W CAP_ACC CAP_O CAP_IMEM

VERILOG_SOURCES := \
  $(ROOT)/rtl/common/tpu_pkg.sv \
  $(ROOT)/rtl/ctrl/tpu_csr.sv

EXTRA_ARGS += -GR=$(R) -GC=$(C)
EXTRA_ARGS += -GCAP_K=$(CAP_K) -GCAP_A=$(CAP_A) -GCAP_W=$(CAP_W)
EXTRA_ARGS += -GCAP_ACC=$(CAP_ACC) -GCAP_O=$(CAP_O) -GCAP_IMEM=$(CAP_IMEM)

include $(shell cocotb-config --makefiles)/Makefile.sim