# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Power side-channel analysis of HQC-1's single-word Barrett reduction (`x mod 17669`, from HQC v5.1.0) on a ChipWhisperer Husky with the CW312T-SAM4S (Cortex-M4) target. The repository holds five SimpleSerial firmwares and the Jupyter notebooks that build, flash, capture, and analyze them. Engineering, documentation, and workflow rules are in `.claude/rules/standards-*.md`. `.gitignore` excludes `.claude/`, so those rules exist only in local checkouts that have them.

### Firmware and notebooks

Each root Barrett notebook builds its firmware with `make -C <folder>` and flashes its `.hex` path with `cw.program_target(..., cw.programmers.SAM4SProgrammer, ...)`. All of them except `register_values.ipynb` save PNG copies of their plots in their figures folder.

| Firmware folder              | What it runs                                                                                                                                                                 | Notebook                                                                                          | Figures                               |
| ---------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------- | ------------------------------------- |
| `simpleserial-barrett`       | C `barrett_reduce`, trigger high before the call and low after it                                                                                                            | `simpleserial-barrett/flash_and_test.ipynb`, `tvla_barrett.ipynb`, `tvla_barrett_alternate.ipynb` | `figures/random`, `figures/alternate` |
| `simpleserial-barrett-sweep` | C reduction with one operation per line. `TRIGGER_STAGE` 1 to 11 moves trigger low one operation earlier per stage.                                                          | `tvla_trigger_sweep.ipynb`                                                                        | `figures/trigger-sweep`               |
| `simpleserial-barrett-asm`   | `barrett.S`: the compiler's instructions for `barrett_reduce`, with the trigger set by direct stores to the PIOA `SODR`/`CODR` registers (pin PA7). `TRIGGER_STAGE` 1 to 15. | `tvla_asm_sweep.ipynb`, `pcc_barrett.ipynb`                                                       | `figures/asm-sweep`, `figures/pcc`    |
| `simpleserial-barrett-regs`  | The same Barrett instructions as `simpleserial-barrett-asm/barrett.S`, with a store after each one into the 19-entry `regs` array                                            | `register_values.ipynb`                                                                           | none                                  |
| `simpleserial-barrett-cpa`   | Copy of `-asm` for the CPA attack. The board keeps a secret `x`. The window instructions read `N` and `mu` from a struct, not from constants. No `TRIGGER_STAGE`.            | `cpa_barrett.ipynb`                                                                               | `figures/cpa`                         |
| `simpleserial-barrett-asm`   | Reuses the `-asm` firmware at `TRIGGER_STAGE` 1 to 15 to characterize the leakage of the Barrett window: which instruction leaks, when, and which bits of `x`. | `leakage_map.ipynb` | `figures/leakage-map` |
| `simpleserial-barrett-asm`   | Fixed `N`, secret `x` per call (real HQC). Three recovery studies in one explained playbook: one-trace rank, averaging, and per-bit, from a single capture. Default 7.37 MHz clock. | `recovery_barrett.ipynb` | `figures/recovery` |

`chipwhisperer_tuning.ipynb` tunes the target clock, ADC multiplier, and gain with ChipWhisperer's own `simpleserial-base` firmware, not a firmware from this repository.

### Board protocol

All five firmwares use SimpleSerial 1.1. Except for `-cpa`, the host sends command `b` with 3 bytes: `x`, lowest byte first. The board replies `r` with 4 bytes, `x mod PARAM_N`, lowest byte first. `simpleserial-barrett-regs` replies with 76 bytes instead: 19 register values of 4 bytes each.

`simpleserial-barrett-cpa` differs. The host sets the secret `x` once with command `k` and 3 bytes, lowest byte first. The board only acknowledges it. Each run, `b` carries 6 bytes: `N` (2 bytes), then `mu` (4 bytes), lowest byte first. The board replies `r` with 4 bytes, `x mod N`. The notebook uses the reply only as a check and never as attack input.

### Analysis method

- TVLA notebooks run a fixed-vs-random Welch t-test (`scipy.stats.ttest_ind`) with `FIXED_X = 1212218`. A sample leaks when `|t|` is above `THRESHOLD = 4.5` in both halves of the traces, with the same sign in both halves.
- `pcc_barrett.ipynb` correlates traces with Hamming-weight and Hamming-distance predictions of each register write. The prediction model needs `CMD_LEN = 3`, the value left in `r1` when the Barrett code starts.
- `cpa_barrett.ipynb` first correlates each register write with the true `x`, with `N` random in `[N_MIN, N_MAX)` for every run. Then it attacks `x` without using it. It finds the windows from the known `mu` and `N` loads, then guesses `x` byte by byte on the low word of the `umull` result, keeping the best `TOP_K` candidates after each byte. A final check tries the shifted candidates and ranks them.
- `leakage_map.ipynb` fixes `N` and varies `x`. It builds a per-instruction, per-cycle PCC map and aligns each instruction to time with the `TRIGGER_STAGE` 1 to 15 sweep. It then attributes each instruction to the bits of `x` it depends on, using a model-side bit-flip sensitivity matrix scaled by the measured PCC.
- `recovery_barrett.ipynb` is the real HQC setting: fixed `N = 17669`, a secret 24-bit `x` per call, the `-asm` firmware. It is a profiled attack, because `N` and `mu` are fixed public constants and give no varying known input for CPA. It is explained at the depth of `cpa_barrett.ipynb`, with diagram images in `docs/img/recovery-*.png` and a "how to read it" note per plot. One capture (`N_PROFILE` different `x`, `N_TARGETS` secret `x` each repeated `N_REPEAT` times) feeds four parts, and the attack never uses the target trace's `x`, only to measure the rank. Part 1 fits multi-point templates (`power = a * HW + b` plus residual covariance) for the five x-dependent values and shows the leak per value. Part 2 ranks the full `x` (2^24), the quotient `q = x // N` (~2^10) and the result `x mod N` (~2^14) from a single trace. Part 3 is Method A: it captures each `x` many times and sweeps the averaging count `M`, which lifts `x mod N` (noise-limited) but leaves `q` flat (information-limited, its Hamming weight is many-to-one). Part 4 is Method B: a per-bit (stochastic) model of the `umull` low word, which recovers `x = low * mu^{-1} mod 2^32` (`mu` is odd, so invertible) by reading the bits of `low`, avoiding the weak quotient. On this board `x mod N` reaches about 58% from one trace and about 83% averaged, `q` and the full `x` are not recovered, and per-bit accuracy sits near the 50% chance line, so the board leaks only the Hamming weight.
- Every power-capture notebook first runs `N_WARMUP` runs and discards their traces.
- `docs/c-vs-assembly-sweep-spikes.md` explains why the C sweep changes the traces and the assembly sweep does not. `docs/barrett-instructions.md` maps the C code to its ARM instructions.

## Prerequisites

| Tool                                                                        | Purpose                                                                                          |
| --------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| ChipWhisperer `v6.1.0`, conda environment `cw`                              | Python API for the Husky and the firmware build system                                           |
| ChipWhisperer clone next to this repository                                 | Provides `firmware/mcu/Makefile.inc`                                                             |
| `arm-none-eabi-gcc`, `arm-none-eabi-objdump`, `arm-none-eabi-nm`            | Builds the firmware. Several notebooks also disassemble the ELF files and read symbol addresses. |
| `jupyter`, `numpy` 2.0 or later, `scipy`, `matplotlib`, `holoviews`, `tqdm` | Used by the notebooks                                                                            |

> [!IMPORTANT]
> The notebooks need the Husky hardware connected. Without it, only the firmware build can be checked.

## Deployment

The repository has no test suite, linter, or CI. A clean firmware build is the main automated check: `_Static_assert` and `#error` stop the build when `PARAM_N_MU` does not match `PARAM_N` or `TRIGGER_STAGE` is out of range.

The commands use `~/chipwhisperer-setup`. Replace it with the folder that holds this repository and the ChipWhisperer clone.

```bash
# Build the TVLA firmware
cd ~/chipwhisperer-setup/sca-barrett-reduction/simpleserial-barrett
make

# Build the C sweep firmware for one trigger position
cd ~/chipwhisperer-setup/sca-barrett-reduction/simpleserial-barrett-sweep
make clean && make TRIGGER_STAGE=5

# Build the assembly sweep firmware for one trigger position
cd ~/chipwhisperer-setup/sca-barrett-reduction/simpleserial-barrett-asm
make clean && make TRIGGER_STAGE=5

# Build the register readback firmware
cd ~/chipwhisperer-setup/sca-barrett-reduction/simpleserial-barrett-regs
make

# Build the CPA firmware
cd ~/chipwhisperer-setup/sca-barrett-reduction/simpleserial-barrett-cpa
make
```

> [!NOTE]
> If the ChipWhisperer clone is in another location, add `FIRMWAREPATH=<chipwhisperer clone>/firmware/mcu` to each `make` command.

Each build writes `<folder>-CWHUSKY.{hex,elf,...}` and `objdir-CWHUSKY/` into the firmware folder. `.gitignore` excludes them.

The quick hardware check flashes the TVLA firmware and compares the board's result for one input with Python's `x % N`:

```bash
# Open the flash and test notebook in the ChipWhisperer environment
conda activate cw
cd ~/chipwhisperer-setup/sca-barrett-reduction/simpleserial-barrett
jupyter notebook flash_and_test.ipynb
```

Run all cells. The test cell must print `10726 10726` with the default modulus.

The root notebooks use paths relative to the repository root, such as `simpleserial-barrett/simpleserial-barrett-CWHUSKY.hex`. Stop the Jupyter server above with Ctrl+C, or open a new terminal, then:

```bash
# Open the analysis notebooks from the repository root
conda activate cw
cd ~/chipwhisperer-setup/sca-barrett-reduction
jupyter notebook
```

## Configuration

| Setting                                               | Where                                                                                                                                                                                                                                  | Default                                                             |
| ----------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------- |
| `PARAM_N`, `PARAM_N_MU`                               | `simpleserial-barrett/simpleserial-barrett.c`, `simpleserial-barrett-sweep/barrett_sweep.c`, `simpleserial-barrett-asm/barrett.S`, `simpleserial-barrett-regs/barrett.S`. `-cpa` has none: the host sends `N` and `mu` with every `b`. | `17669`, `243079` (HQC-1)                                           |
| `N`                                                   | First code cell of each root Barrett notebook except `cpa_barrett.ipynb`, and the test cell of `simpleserial-barrett/flash_and_test.ipynb`                                                                                             | Must match `PARAM_N`                                                |
| `MU`                                                  | First code cell of `pcc_barrett.ipynb` and `register_values.ipynb`                                                                                                                                                                     | Must match `PARAM_N_MU`                                             |
| `SECRET_X`, `N_MIN`, `N_MAX`, `TOP_K`, `MARGIN`       | First code cell of `cpa_barrett.ipynb`. `N_MIN` and `N_MAX` bound the random `N`. `TOP_K` is the candidate count kept after each byte. `MARGIN` is the cycles skipped after the `mu` and `N` load peaks.                               | `1212218`, `2**14`, `2**16`, `2048`, `1`                            |
| `TRIGGER_STAGE`                                       | `make TRIGGER_STAGE=<n>` in `-sweep` (1 to 11) and `-asm` (1 to 15)                                                                                                                                                                    | `1`, the full window                                                |
| `FIRMWAREPATH`                                        | `make FIRMWAREPATH=<path>`                                                                                                                                                                                                             | `../../chipwhisperer/firmware/mcu`, relative to the firmware folder |
| `FIXED_X`, `N_TRACES`, `SAMPLES`, `SEED`, `THRESHOLD` | First code cell of the four `tvla_*.ipynb` notebooks, `pcc_barrett.ipynb`, and `cpa_barrett.ipynb`. The last two have no `FIXED_X`, and their leak limit is `THRESHOLD / sqrt(N_TRACES)` on the correlation.                           | See each notebook                                                   |
| `N`, `MU`, `N_TRACES`, `SAMPLES`, `SEED`, `MARGIN` | First code cell of `leakage_map.ipynb`. The Functions cell hard-codes `N` and `MU` too. | `17669`, `243079`, see the notebook |
| `N`, `MU`, `MUINV`, `LOW_BITS`, `N_PROFILE`, `N_TARGETS`, `N_REPEAT`, `M_SWEEP`, `M_AVG`, `FULLX_TARGETS`, `SAMPLES`, `ADC_MUL`, `CAP`, `CUTOFF` | First code cell of `recovery_barrett.ipynb`. One capture feeds all four parts; `MUINV` is `mu^{-1} mod 2^32`. Default 7.37 MHz clock. | `17669`, `243079`, computed, `32`, `8000`, `12`, `500`, `[1,5,25,100,500]`, `500`, `6`, `256`, `8`, `32`, `0.12` |

Rules that span several files:

- The modulus is duplicated in four firmware sources and in every Barrett notebook except `cpa_barrett.ipynb` (`N`, and `MU` in `pcc_barrett.ipynb`, `register_values.ipynb`, `leakage_map.ipynb`, and `recovery_barrett.ipynb`). Change all of them together. `cpa_barrett.ipynb` picks `N` per run and computes `mu` from it.
- The Barrett instructions in `simpleserial-barrett-asm/barrett.S` and `simpleserial-barrett-regs/barrett.S` must stay identical. `register_values.ipynb` compares their disassembly with `arm-none-eabi-objdump`. The `-regs` firmware has extra stores that change the timing, so never use it for power traces.
- `tvla_trigger_sweep.ipynb` and `tvla_asm_sweep.ipynb` rebuild their firmware once per test with `make clean` and `make TRIGGER_STAGE=<test>`. The `.hex` on disk afterwards is the last stage built. `pcc_barrett.ipynb` and `register_values.ipynb` rebuild the `-asm` firmware at stage 1 before they use it.
- The window instructions of `simpleserial-barrett-cpa/barrett.S` must match `model()` in the Functions cell of `cpa_barrett.ipynb`. `cpa_barrett.ipynb` builds the `-cpa` firmware itself with `make`. The Barrett instructions in `simpleserial-barrett-asm/barrett.S` must match `intermediates()` in the Functions cell of `recovery_barrett.ipynb`, which builds the `-asm` firmware itself.
- The notebooks are large (up to about 4 MB) because they keep their outputs. Inspect them with a script that loads the JSON and prints the code cells, not by reading the raw file.

## Cleanup

```bash
# Remove the build files of all five firmwares
cd ~/chipwhisperer-setup/sca-barrett-reduction
for d in simpleserial-barrett simpleserial-barrett-sweep simpleserial-barrett-asm simpleserial-barrett-regs simpleserial-barrett-cpa; do make -C "$d" clean; done

# Remove saved traces and Jupyter cache folders
cd ~/chipwhisperer-setup/sca-barrett-reduction
rm -f tvla_*_traces.npz tvla_*_traces.csv pcc_*_traces.npz cpa_*_traces.npz leakage_*_traces.npz
rm -rf .ipynb_checkpoints simpleserial-barrett/.ipynb_checkpoints
```

> [!WARNING]
> `.gitignore` does not exclude the saved `tvla_*_traces.npz`, `tvla_*_traces.csv`, `pcc_*_traces.npz`, `cpa_*_traces.npz`, and `leakage_*_traces.npz` files. Do not commit them.
