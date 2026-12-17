SIM ?= verilator
TOPLEVEL_LANG = verilog
TOPLEVEL = tpu_g24_top
COCOTB_TEST_MODULES = test_g24
SIM_BUILD ?= sim_build/integ
COCOTB_RESULTS_FILE ?= $(SIM_BUILD)/results.xml

.NOTPARALLEL:

COCOTB_HDL_TIMEUNIT = 1ns
COCOTB_HDL_TIMEPRECISION = 1ps

ROOT := $(abspath $(CURDIR)/../..)
PORTFOLIO := $(abspath $(ROOT)/..)
export PATH := $(PORTFOLIO)/.venv/bin:$(PORTFOLIO)/.tools/oss-cad-suite/bin:$(PATH)
export PYTHONPATH := $(ROOT):$(CURDIR):$(PYTHONPATH)

R ?= 4
C ?= 4
CAP_A ?= 4096
CAP_W ?= 4096
CAP_ACC ?= 2048
CAP_O ?= 2048
export R C CAP_A CAP_W CAP_ACC CAP_O

VERILOG_SOURCES := \
	$(ROOT)/rtl/common/tpu_pkg.sv \
	$(ROOT)/rtl/mxu/tpu_pe.sv \
	$(ROOT)/rtl/mxu/tpu_skew.sv \
	$(ROOT)/rtl/mxu/tpu_mxu.sv \
	$(ROOT)/rtl/memory/tpu_spad.sv \
	$(ROOT)/rtl/compute/tpu_tile_loader.sv \
	$(ROOT)/rtl/compute/tpu_compute.sv \
	$(ROOT)/rtl/vec/tpu_vec.sv \
	$(ROOT)/rtl/integ/tpu_g24_top.sv

EXTRA_ARGS += -GR=$(R) -GC=$(C)
EXTRA_ARGS += -GCAP_A=$(CAP_A) -GCAP_W=$(CAP_W) -GCAP_ACC=$(CAP_ACC) -GCAP_O=$(CAP_O)
EXTRA_ARGS += --x-assign fast --x-initial fast

include $(shell cocotb-config --makefiles)/Makefile.sim