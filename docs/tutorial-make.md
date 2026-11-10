# Make in 45 minutes, for this repo

`make` reads a `Makefile` and runs only the commands whose outputs are
missing or older than their inputs. We use it for:

- `test/Makefile`: cocotb's simulation harness (`make` in `test/` runs the tests; CI does the same).
- Soon, assembling `firmware/*.asm` into `.hex` files that tests and the loader use.

Run `make` **inside WSL Ubuntu**, not PowerShell (`docs/SETUP.md`). Every
example here was run with GNU Make 4.4.1 in WSL.

## 1. One rule

```make
firmware/uart_tx.hex: firmware/uart_tx.asm tools/asm.py
	python3 tools/asm.py firmware/uart_tx.asm -o firmware/uart_tx.hex
```

```
target: prerequisites
<TAB>recipe (shell command)
```

- **target**: the file this rule makes.
- **prerequisites**: the files it is made from.
- **recipe**: the shell commands. **Each recipe line must start with a real
  TAB character, not spaces.** Spaces give `Makefile:2: *** missing separator.  Stop.`

Make compares timestamps. If `uart_tx.hex` is older than `uart_tx.asm` *or*
older than `tools/asm.py`, the recipe runs. Otherwise it prints
`Nothing to be done`. Listing the assembler as a prerequisite means fixing an
assembler bug rebuilds every program automatically.

Each recipe line runs in its **own shell**, so `cd` does not carry over:

```make
bad:
	cd test
	make            # runs in the ORIGINAL directory
good:
	cd test && $(MAKE)
```

Put `@` in front of a line to stop make from echoing the command: `@echo done`.

## 2. Variables

```make
SIM ?= icarus          # set only if not already set (command line or environment wins)
ASM := python3 tools/asm.py   # := expands once, right now
X    = $(Y)            # =  expands every time X is used, so later changes to Y show up
VERILOG_SOURCES += tb.v       # append
```

Use `$(NAME)` to read a variable. Override from the command line:

```sh
make SIM=verilator     # beats both ?= and plain = in the Makefile
SIM=verilator make     # environment: beats ?= only
```

`=` versus `:=`, verified:

```make
X = $(Y)
Y = late
Z := $(Y)     # Z is "late" now and stays "late"
Y = later
# X prints "later", Z prints "late"
```

Use `:=` unless you specifically need late expansion.

## 3. Automatic variables and pattern rules

Writing one rule per program does not scale. A **pattern rule** uses `%` as a
wildcard:

```make
firmware/%.hex: firmware/%.asm tools/asm.py
	python3 tools/asm.py $< -o $@
```

| Variable | Means |
| --- | --- |
| `$@` | the target (`firmware/uart_tx.hex`) |
| `$<` | the first prerequisite (`firmware/uart_tx.asm`) |
| `$^` | all prerequisites |

Combine it with two functions to build every program:

```make
SRCS  := $(wildcard firmware/*.asm)    # all .asm files
HEXES := $(SRCS:.asm=.hex)             # same names, .hex instead of .asm
all: $(HEXES)
```

## 4. Phony targets

`clean`, `all` and `test` are not files. Declare them so a stray file called
`clean` cannot block them:

```make
.PHONY: all clean test
```

The first target in the file is the default when you type plain `make`.

## 5. Conditionals and includes

From our `test/Makefile`:

```make
ifneq ($(GATES),yes)
SIM_BUILD = sim_build/rtl          # normal RTL simulation
VERILOG_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))
else
SIM_BUILD = sim_build/gl           # gate-level: the netlist from the GDS flow
VERILOG_SOURCES += $(PWD)/gate_level_netlist.v
endif

include $(shell cocotb-config --makefiles)/Makefile.sim
```

- `ifneq (a,b)` ... `else` ... `endif` chooses lines at parse time.
  `make GATES=yes` picks the second branch.
- `$(addprefix ../src/,a.v b.v)` gives `../src/a.v ../src/b.v`.
- `$(shell cmd)` runs a command and pastes its output.
- `include` pulls in another makefile. Here cocotb's `Makefile.sim` supplies the
  actual targets (`sim`, `clean`, and the default), driven by the variables
  we set (`SIM`, `TOPLEVEL`, `VERILOG_SOURCES`, `COCOTB_TEST_MODULES`).
  That is why our file has variables but almost no rules of its own.

## 6. Our `test/Makefile`, line by line

```make
SIM ?= icarus                     # simulator; override with make SIM=verilator
FST ?= -fst                       # waveform format for Icarus
TOPLEVEL_LANG ?= verilog
SRC_DIR = $(PWD)/../src           # see the warning in section 7
PROJECT_SOURCES = project.v uart_tx.v   # keep in sync with info.yaml source_files
...
COMPILE_ARGS += -I$(SRC_DIR)      # lets testbenches `include files from src/
VERILOG_SOURCES += $(PWD)/tb.v    # the Verilog wrapper around the design
TOPLEVEL = tb                     # top module of the simulation
COCOTB_TEST_MODULES = test        # runs test/test.py
```

Common commands (in `test/`):

```sh
make                                   # RTL simulation, all tests in test.py
make clean && make                     # force a full rebuild
make GATES=yes                         # gate-level simulation (needs gate_level_netlist.v from CI)
COCOTB_TEST_FILTER=test_uart make      # only tests whose name matches the regex (cocotb 2.x)
make COCOTB_TEST_MODULES=test_uart     # run test/test_uart.py instead of test.py
python -m cocotb_tools.check_results results.xml   # exit code 1 if any test failed
```

`make` itself returns success even when cocotb tests fail, which is why CI
runs `check_results` afterwards. Do the same locally before claiming a pass.

**Adding a source file:** put `core.v` in `src/`, then add it to
`PROJECT_SOURCES` here *and* to `source_files` in `info.yaml`
([tutorial-yaml.md](tutorial-yaml.md)).

## 7. Warning: `$(PWD)` and `make -C`

`$(PWD)` is the shell's environment variable, not something make updates.
`make -C test` changes directory but leaves `PWD` pointing at the parent.
Verified:

```
cd sub && $(MAKE) show    ->  sub sees PWD=.../mk/sub   CURDIR=.../mk/sub
$(MAKE) -C sub show       ->  sub sees PWD=.../mk       CURDIR=.../mk/sub
```

Our `test/Makefile` builds `SRC_DIR` from `$(PWD)`, so calling it with
`make -C test` from the repo root would look for sources in the wrong
place. Either call it as `cd test && $(MAKE)` (what CI does), or change the
Makefile to use `$(CURDIR)`, which make always sets to the real directory. The
Tiny Tapeout template ships with `$(PWD)`, so keep `cd test && make` unless we
decide to change it.

## 8. A root Makefile for firmware (when `tools/asm.py` exists)

Proposed, not yet in the repo:

```make
ASM   := python3 tools/asm.py
SRCS  := $(wildcard firmware/*.asm)
HEXES := $(SRCS:.asm=.hex)

all: $(HEXES)

firmware/%.hex: firmware/%.asm tools/asm.py
	$(ASM) $< -o $@

test: $(HEXES)
	cd test && $(MAKE) && python -m cocotb_tools.check_results results.xml

clean:
	rm -f $(HEXES)
	cd test && $(MAKE) clean

.PHONY: all test clean
```

`make test` reassembles only the programs that changed, then runs the
simulation. Use `$(MAKE)` rather than `make` inside recipes so flags like
`-n` and `-j` are passed down.

## 9. Debugging a Makefile

| Command | Shows |
| --- | --- |
| `make -n` | the commands it would run, without running them (dry run) |
| `make -B` | rebuild everything regardless of timestamps |
| `make -d \| less` | why each target was or was not rebuilt (verbose) |
| `make -p \| less` | every variable and rule after parsing, including cocotb's |
| `$(info SRC_DIR=$(SRC_DIR))` | add this line anywhere to print a value at parse time |

## 10. Exercises (15 minutes, in a scratch directory inside WSL)

1. Create `firmware/a.asm` and `firmware/b.asm`, and a fake assembler that
   copies its input: `cp $< $@` as the recipe. Write the pattern-rule Makefile
   from section 8 without the `test` target. Run `make` twice. The second run
   must print `Nothing to be done for 'all'.`
2. `touch firmware/a.asm` and run `make`. Only `a.hex` should rebuild.
3. Replace one recipe TAB with spaces and read the error.
4. Run `make -n clean`. Nothing is deleted, but you see what would be.
5. In `test/`, run `make` and then `python -m cocotb_tools.check_results results.xml`. Note the exit codes of both (`echo $?`).
