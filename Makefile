# SHA-256 File-Integrity Checker - open-source flow (Verilog-2005 + Python)
.PHONY: all vectors sim figures schematics lint audit yosys depth mutation clean

all: audit sim yosys

vectors:
	python3 python/generate_test_vectors.py --outdir vectors

sim:
	./scripts/run_all_sims.sh

figures:
	python3 scripts/plot_figures.py

schematics:
	./scripts/make_schematics.sh

lint:
	verilator --lint-only -Wall -Wno-DECLFILENAME --default-language 1364-2005 \
	    --top-module sha256_file_integrity_top rtl/*.v

audit:
	python3 scripts/audit.py

yosys:
	./scripts/run_yosys.sh

depth:
	./scripts/logic_depth.sh

mutation: vectors
	python3 scripts/mutation_test.py

clean:
	rm -rf build tb/cocotb/sim_build tb/cocotb/results.xml tb/cocotb/__pycache__ \
	       python/__pycache__ sim/*.vvp *.vcd
