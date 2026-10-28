# Setup guide (about 60 to 90 minutes)

For a new teammate. Follow it top to bottom; every step ends with a check you can run. The Windows path (WSL2) is the one tested on nassar's machine. Linux users skip step 1. macOS users use the macOS build of the OSS CAD Suite in step 3 and skip step 1.

**You are done when** step 7 prints `PASS=1 FAIL=0` and `LINT OK`, and step 9's PR is merged.

## 0. What you need first

- A GitHub account that has accepted the invitation to `prmtvnassar/protocol-emulator-asic` (check your email or github.com/notifications).
- About 15 GB of free disk and 10 GB of RAM to spare (the local hardening step later needs it).
- Windows 11 (or Windows 10 22H2) with virtualisation enabled in the BIOS, or Linux, or macOS.

## 1. Windows only: install Ubuntu 24.04 under WSL2

PowerShell as administrator:

```
wsl --install -d Ubuntu-24.04
```

Restart when asked, open **Ubuntu** from the Start menu, and create a username and password.
Use 24.04, not 22.04: local hardening needs Python 3.11 or newer and 22.04 ships 3.10.
**Check:** `wsl -l -v` in PowerShell shows Ubuntu-24.04 with VERSION 2, and `python3 --version` inside it prints 3.12.

Everything below runs **inside Ubuntu**, not PowerShell.

## 2. Base packages

```
sudo apt update && sudo apt install -y build-essential git python3-pip python3-venv gtkwave curl
```

**Check:** `git --version && make --version | head -1 && gtkwave --version | head -1`

## 3. OSS CAD Suite (the simulators and synthesis tools)

It bundles Icarus Verilog, Verilator, Yosys, SymbiYosys, nextpnr and cocotb in one download.

1. Open https://github.com/YosysHQ/oss-cad-suite-build/releases and download the latest `oss-cad-suite-linux-x64-*.tgz` (macOS: `darwin-arm64` or `darwin-x64`).
2. Install it:
   ```
   cd ~ && tar xzf ~/Downloads/oss-cad-suite-linux-x64-*.tgz   # adjust the path to where the file landed
   echo 'source ~/oss-cad-suite/environment' >> ~/.bashrc
   source ~/.bashrc
   ```
   (From WSL, Windows downloads are under `/mnt/c/Users/<you>/Downloads/`.)

**Check:** all of these print a version, none says "not found":
```
iverilog -V | head -1; verilator --version; yosys -V; sby --help | head -1; cocotb-config --version
```

## 4. Git identity and an SSH key

```
git config --global user.name "Your Name"
git config --global user.email "you@example.com"      # the email on your GitHub account
ssh-keygen -t ed25519 -C "you@example.com"             # press Enter for the defaults
cat ~/.ssh/id_ed25519.pub
```

Copy the printed line into GitHub: Settings, SSH and GPG keys, New SSH key.
**Check:** `ssh -T git@github.com` says `Hi <your-username>! You've successfully authenticated`.

## 5. Clone the repo into the Linux filesystem

Do **not** clone under `/mnt/c/...`: it is several times slower and breaks file permissions.

```
mkdir -p ~/projects && cd ~/projects
git clone git@github.com:prmtvnassar/protocol-emulator-asic.git
cd protocol-emulator-asic
git log --oneline | head -3
```

**Check:** you see the latest commits, and `ls` shows `src test docs tools TASKS.md`.

## 6. VS Code (optional but recommended)

Install VS Code on Windows, then the extensions **WSL** and **Verilog-HDL/SystemVerilog** (mshr-h.veriloghdl). From Ubuntu in the repo folder run `code .` and VS Code opens connected to WSL.

## 7. Run the tests and the lint

```
cd ~/projects/protocol-emulator-asic/test && make -B
python -m cocotb_tools.check_results results.xml
cd .. && bash tools/lint.sh
```

**Expected:** `TESTS=1 PASS=1 FAIL=0` and `LINT OK`.
Waveform: `gtkwave test/tb.fst` (WSLg on Windows 11 opens the window; on older systems install the Windows build of GTKWave and open the file from `\\wsl$\Ubuntu-24.04\home\<you>\projects\...`).

If `make` complains about cocotb, install the version CI uses: `python3 -m venv ~/.venvs/tt && source ~/.venvs/tt/bin/activate && pip install -r test/requirements.txt`, then rerun.

## 7b. Prepare for local hardening (do this now, use it in task INF-10)

The local GDS flow is Tiny Tapeout's own; it needs **Python 3.11+** (step 1 gives 3.12) and **Docker**.
Install Docker Desktop (Windows: Settings, General, "Use the WSL 2 based engine"; Resources, WSL integration, enable Ubuntu-24.04).
**Check:** `docker run --rm hello-world` inside Ubuntu prints "Hello from Docker!".

The steps themselves (from https://tinytapeout.com/guides/local-hardening/, the source of truth; re-read it before running) are, in short: clone `tt-support-tools` into a `tt/` folder of the repo, create a Python venv and `pip install -r tt/requirements.txt`, then set

```
export PDK_ROOT=~/ttsetup/pdk
export PDK=ihp-sg13cmos5l
export LIBRELANE_TAG=3.1.0.dev4   # the guide: this PDK needs 3.1.0.dev4 or newer; the gds action's "librelane-version" input has the current value
pip install librelane==$LIBRELANE_TAG
```

and run the guide's `tt_tool.py` harden command. Do not run it before INF-07 (there is nothing worth hardening yet).

## 8. Know the workflows

Every push runs these on GitHub (Actions tab):

| Job | What it does | Green means | Takes |
| --- | --- | --- | --- |
| `test` | cocotb simulation of `test/test.py` | RTL behaves as tested | about 1 min |
| `lint` | Verilator on every file in `info.yaml` | no undriven outputs, latches, width bugs | about 1 min |
| `docs` | checks `info.yaml` pinout and `docs/info.md` sections | the datasheet is complete | about 1 min |
| `gds` | synthesise, place and route the design at the size in `info.yaml` | the chip builds | about 50 min |
| `precheck` | Tiny Tapeout's fabrication checks (DRC and others) | the layout is submittable | after `gds` |
| `gl_test` | runs your tests on the synthesised gate netlist | the real netlist behaves like the RTL | after `gds` |
| `fpga` | builds an iCE40UP5K bitstream (manual only) | the design fits that FPGA | manual |

Rules we work by:
- No direct pushes to `main`. One task = one branch named after the task ID (`REF-01-uart-tx`) = one pull request. (GitHub branch protection needs a public repo or a paid plan, so this is by agreement, not enforced.)
- Open the PR, let `test`, `lint` and `docs` go green, ask the other person to review, then merge. The slow `gds` run is allowed to finish after the merge, but check it.
- Before any push that touches `src/`: run step 7 locally. A red CI run costs everyone time.
- Every output you declare must be driven, or synthesis deletes the logic that feeds it.
- Commit messages start with the task ID: `REF-01: baud counter and 8N1 FSM`.

## 9. Your first pull request (the smoke test)

```
git checkout -b setup-<yourname>
```

Add one row to the table below (your name, date, OS, and the output of `verilator --version`), then:

```
git add docs/SETUP.md
git commit -m "SETUP: <yourname> environment verified"
git push -u origin setup-<yourname>
gh pr create --fill     # or open the link git prints
```

Ask the other maintainer to review and merge. When the `test`, `lint` and `docs` jobs are green on your PR, your whole path (clone, edit, push, CI, review) is proven.

| Name | Date | OS | Verilator | Notes |
| --- | --- | --- | --- | --- |
| Youssef | 2026-10-28 | Windows 11 + WSL2 Ubuntu | 5.053 | `make -B` and `tools/lint.sh` pass |

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `wsl --install` says virtualisation is disabled | Enable "Intel VT-x" / "SVM" in the BIOS, then retry |
| `iverilog: command not found` in a new terminal | `source ~/oss-cad-suite/environment` is missing from `~/.bashrc` (step 3) |
| `Permission denied (publickey)` on clone | The SSH key is not on GitHub yet (step 4) |
| `make` is very slow or fails on permissions | The repo is under `/mnt/c`; re-clone into `~/projects` (step 5) |
| cocotb `No module named cocotb_tools` | `pip install -r test/requirements.txt` inside a venv (step 7) |
| `gtkwave` shows no window | Windows 10 without WSLg: install the Windows GTKWave and open the file through `\\wsl$\...` |
| `lint` fails with `DECLFILENAME` | Already disabled in `tools/lint.sh`; make sure you pulled `main` |
