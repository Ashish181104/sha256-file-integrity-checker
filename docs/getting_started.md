# Getting started

Two ways to run the project: the open-source flow on Linux/WSL, or Python in
VS Code plus simulation in AMD Vivado on Windows.

## 1. Linux / WSL (open-source tools)

Install Icarus Verilog (≥ 11), Python 3, and optionally cocotb, Verilator and Yosys.

```bash
make vectors        # python3 python/generate_test_vectors.py --outdir vectors
make sim            # full regression (see scripts/run_all_sims.sh)
```

Expected end of `make sim`:

```
system PRECOMPUTE=1 RAM=distributed : SUMMARY tests=40 pass=40 errors=0 | 40 results checked, 0 failures
...
error cases       : ALL ERROR-CASE TESTS PASSED
view wrapper      : 40 files summarised
REGRESSION PASSED
```

## 2. Windows: Python in VS Code, simulation in Vivado

### 2.1 Make the test vectors (VS Code)

1. **File → Open Folder** → this repository.
2. **Terminal → New Terminal**.
3. Generate the standard 40-file set:

   ```powershell
   py python\generate_test_vectors.py --outdir C:/demo_vectors
   ```

   or convert one file of your own (see [test_any_file.md](test_any_file.md)):

   ```powershell
   del C:\demo_vectors\manifest.txt
   py python\file_to_vectors.py examples\hello.txt --outdir C:/demo_vectors --name hello --tamper 2
   ```

`file_to_vectors.py` **appends** to `manifest.txt`; delete the old manifest first if you only
want the new files to run.

### 2.2 Simulate (Vivado)

1. Create an RTL project and add all files in `rtl/` as **design sources**.
2. Add `tb/tb_sha256_file_integrity.v` and `tb/sha256_checker_monitors.v` as **simulation sources**
   (also `tb/tb_sha256_view.v` if you want the clean wave view).
3. Set the testbench folder: **Simulation Settings → Elaboration → Generics/Parameters**:
   `VEC_DIR = "C:/demo_vectors"` and, for files larger than 8 KiB, `MAXLEN` ≥ file size in bytes.
   Alternatively edit the two `parameter` lines at the top of the testbench.
4. **Run Simulation → Run Behavioral Simulation**, then type `run all` in the Tcl console.
5. Read the result:

   ```
   RESULT hello          len=11 digest=b94d27b9… match=1 error=000 cycles=136
   RESULT hello_tampered len=11 digest=184db51a… match=0 error=000 cycles=136
   ALL TESTS PASSED
   ```

6. Optional independent check (VS Code):

   ```powershell
   py python\verify_digest.py <project>.sim\sim_1\behav\xsim\simulate.log --vectors C:/demo_vectors
   ```

### 2.3 Clean wave window: `tb_sha256_view.v`

The system testbench has many bookkeeping variables, so its wave window is crowded.
`tb/tb_sha256_view.v` instantiates the **unchanged** testbench and shows only:

| Signal | Meaning | Radix |
|---|---|---|
| `test_name` | file being processed | ASCII |
| `file_bytes` | file size | unsigned |
| `start`, `last_byte`, `busy`, `done` | transaction timing | – |
| `digest`, `ref_digest` | computed and expected SHA-256 | hex |
| `match`, `error` | result | – / binary |
| `result_no`, `result_match`, `result_digest` | last result, held until the next `done` | – |
| `match_history`, `files_matched` | one bit per finished file (newest on the right), count of matches | binary / unsigned |

Right-click `tb_sha256_view` → **Set as Top**, set its `VEC_DIR`/`MAXLEN` parameters, and run.
It also prints one `VIEW file N name match=…` line per file.

`match` itself is high only from `done` until the next `start` (a few cycles), because it is
cleared at every new transaction. When zoomed out, read `result_match` or `match_history`.

### 2.4 Synthesis note (533 ports)

Synthesize and implement **out-of-context**. The top level has 533 ports, more than any
small FPGA package has pins. A normal run fails with
`[Place 30-415] IO Placement failed due to overutilization`. Use
`scripts/run_synth.tcl` / `scripts/run_impl.tcl`, or in the GUI:
Settings → Synthesis → More Options `-mode out_of_context`.

## 3. Windows without Vivado (Icarus in VS Code)

Install Icarus Verilog for Windows (tick "add to PATH" and GTKWave), then in the VS Code terminal:

```powershell
iverilog -g2005 -s tb_sha256_file_integrity -o sim.vvp tb\tb_sha256_file_integrity.v tb\sha256_checker_monitors.v (Get-ChildItem rtl\*.v).FullName
vvp sim.vvp            # add +vcd to write tb_sha256_file_integrity.vcd for GTKWave
```

The testbench's default `VEC_DIR` is `vectors` (relative to the folder where `vvp` runs).
