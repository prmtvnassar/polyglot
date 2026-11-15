# Setup

Tested on Windows 11 with WSL2 (Ubuntu 24.04) and on Ubuntu. On macOS use the macOS build of the OSS CAD Suite and skip step 1.

**You are done when** step 5 prints `ALL ENGINE TESTS PASS`, `PASS=1 FAIL=0` and `LINT OK`.

## 1. Windows only: Ubuntu 24.04 under WSL2

PowerShell as administrator, then restart:

```
wsl --install -d Ubuntu-24.04
```

Use 24.04, not 22.04: the local chip build needs Python 3.11 or newer. Everything below runs inside Ubuntu.

## 2. Base packages

```
sudo apt update && sudo apt install -y build-essential git python3-pip python3-venv gtkwave curl nodejs
```

## 3. OSS CAD Suite

One download with Icarus Verilog, Verilator, Yosys, SymbiYosys, nextpnr and cocotb.

1. Download the latest `oss-cad-suite-linux-x64-*.tgz` from https://github.com/YosysHQ/oss-cad-suite-build/releases
2. Install it:
   ```
   cd ~ && tar xzf ~/Downloads/oss-cad-suite-linux-x64-*.tgz
   echo 'source ~/oss-cad-suite/environment' >> ~/.bashrc && source ~/.bashrc
   ```

**Check:** `iverilog -V | head -1; verilator --version; yosys -V; cocotb-config --version; node --version`

## 4. Clone

On Windows, clone inside the Linux filesystem, not under `/mnt/c` (slow, and it breaks file permissions).

```
mkdir -p ~/projects && cd ~/projects
git clone git@github.com:prmtvnassar/protocol-emulator-asic.git
```

## 5. Run the tests and the lint

```
bash test/engine/run.sh
cd test && make -B && python -m cocotb_tools.check_results results.xml
cd .. && bash tools/lint.sh
```

If `make` complains about cocotb: `python3 -m venv ~/.venvs/tt && source ~/.venvs/tt/bin/activate && pip install -r test/requirements.txt`, then rerun.

## 6. Local chip build (later)

Needs Python 3.11+ and Docker. Follow https://tinytapeout.com/guides/local-hardening/ with:

```
export PDK_ROOT=~/ttsetup/pdk
export PDK=ihp-sg13cmos5l
export LIBRELANE_TAG=3.1.0.dev4   # or the gds action's current "librelane-version"
```

## 7. CI jobs

Every push runs these on GitHub (Actions tab):

| Job | What it does | Takes |
| --- | --- | --- |
| `test` | cocotb simulation of `test/test.py` | about 1 min |
| `lint` | Verilator on every file in `info.yaml` | about 1 min |
| `docs` | Checks the `info.yaml` pinout and the `docs/info.md` sections | about 1 min |
| `gds` | Builds the chip layout at the size in `info.yaml` | about 50 min |
| `precheck` | Tiny Tapeout's fabrication checks | after `gds` |
| `gl_test` | Runs the tests on the built gate-level netlist | after `gds` |
| `fpga` | Builds an iCE40UP5K image | manual |

Before any push that touches `src/`, run step 5 locally.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `wsl --install` says virtualisation is disabled | Enable "Intel VT-x" / "SVM" in the BIOS |
| `iverilog: command not found` in a new terminal | `source ~/oss-cad-suite/environment` is missing from `~/.bashrc` |
| `Permission denied (publickey)` on clone | Add your SSH key to GitHub |
| `make` is slow or fails on permissions | The repo is under `/mnt/c`; clone into `~/projects` |
| `No module named cocotb_tools` | `pip install -r test/requirements.txt` inside a venv |
