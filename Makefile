ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
PORTFOLIO := $(abspath $(ROOT)/..)
export PATH := $(PORTFOLIO)/.venv/bin:$(PORTFOLIO)/.tools/oss-cad-suite/bin:$(PATH)
PYTHON := $(PORTFOLIO)/.venv/bin/python

# Keep one Verilator build active even under make -j.
.NOTPARALLEL:
.PHONY: smoke gen numeric lint sim-pe sim-1x1 sim-4x4 sim-8x8 formal-pe test-g2 test-g3 regression verify-manifest demo demo-g2

smoke: numeric lint sim-pe sim-1x1 sim-4x4 sim-8x8

gen:
	$(PYTHON) $(ROOT)/scripts/gen_pkg.py

numeric:
	$(PYTHON) $(ROOT)/verification/unit/test_numeric.py

lint:
	verilator --lint-only --top-module tpu_array rtl/common/tpu_pkg.sv rtl/mxu/*.sv

sim-pe:
	$(MAKE) -C $(ROOT)/verification/unit sim SIM=verilator TOPLEVEL=tpu_pe G1_DUT=pe SIM_BUILD=sim_build/pe

sim-1x1:
	$(MAKE) -C $(ROOT)/verification/unit sim SIM=verilator TOPLEVEL=tpu_array G1_DUT=array G1_R=1 G1_C=1 SIM_BUILD=sim_build/r1c1

sim-4x4:
	$(MAKE) -C $(ROOT)/verification/unit sim SIM=verilator TOPLEVEL=tpu_array G1_DUT=array G1_R=4 G1_C=4 SIM_BUILD=sim_build/r4c4

sim-8x8:
	$(MAKE) -C $(ROOT)/verification/unit sim SIM=verilator TOPLEVEL=tpu_array G1_DUT=array G1_R=8 G1_C=8 SIM_BUILD=sim_build/r8c8

formal-pe:
	sby -f verification/formal/tpu_pe.sby

test-g2:
	$(MAKE) -C verification/memory
	$(MAKE) -C verification/compute
	$(MAKE) -C verification/vec
	$(MAKE) -C verification/integ

test-g3:
	$(MAKE) -C verification/seq
	$(MAKE) -C verification/csr
	$(MAKE) -C verification/dma
	$(MAKE) -C verification/top

regression: smoke formal-pe test-g2 test-g3

demo-g2:
	$(MAKE) -C verification/integ

demo:
	$(MAKE) -C verification/top

MANIFEST ?= $(ROOT)/.source-manifest.sha256

verify-manifest:
	$(PYTHON) scripts/verify_manifest.py "$(MANIFEST)"
