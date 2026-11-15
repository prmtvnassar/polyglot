# Make, explained for this repo

Make runs commands for you and remembers enough to skip the ones that do not
need to run again. This page builds it up one idea at a time, using the two
places our repo uses it:

- `test/Makefile` runs the cocotb simulations. Typing `make` inside `test/`
  runs every test, and CI does the same.
- Later, a root Makefile will assemble `firmware/*.asm` into the `.hex` files
  that the tests and the loader read (section 11).

Run `make` **inside WSL Ubuntu**, not PowerShell (`docs/SETUP.md`). Every
output quoted here came from GNU Make 4.4.1 in WSL, and the cocotb parts from
cocotb 2.0.1, the version `test/requirements.txt` pins.

## 1. The problem make solves

Say we have five firmware programs, each assembled with a command like

```sh
python3 tools/asm.py firmware/uart_tx.asm -o firmware/uart_tx.hex
```

You could put five of these lines in a shell script and run it every time.
That works, but it reassembles all five when you changed one, and it has no
idea that a change to `tools/asm.py` means all five must be redone.

Make solves both. For each output file you tell it two things: which files it
is made from, and which command makes it. Make then compares **modification
times** (the "last changed" timestamp every file carries) and runs only the
commands whose output is missing or older than one of its inputs.

That is the whole mental model: **a list of "this file is made from those
files by this command", plus timestamps.** Everything else in this tutorial is
shorthand for writing that list.

## 2. A first rule

A Makefile is a list of **rules**. Here is one:

```make
firmware/uart_tx.hex: firmware/uart_tx.asm tools/asm.py
	python3 tools/asm.py firmware/uart_tx.asm -o firmware/uart_tx.hex
```

Its shape is always:

```
target: prerequisites
<TAB>recipe
```

- The **target**, left of the colon, is the file this rule produces.
- The **prerequisites**, right of the colon, are the files it is made from.
- The **recipe**, on the indented lines below, is the shell command (or
  commands) that turns the prerequisites into the target.

What make does when you type `make firmware/uart_tx.hex`:

1. It finds the rule whose target is `firmware/uart_tx.hex`.
2. It looks at each prerequisite. If a prerequisite has a rule of its own,
   make brings that file up to date first. Here neither does, so they only
   have to exist. If one is missing, make stops:
   `No rule to make target 'firmware/uart_tx.asm', needed by 'firmware/uart_tx.hex'.  Stop.`
3. It compares timestamps. If the `.hex` does not exist, or either
   prerequisite was changed after the `.hex` was written, the recipe runs.
4. Otherwise it prints `make: 'firmware/uart_tx.hex' is up to date.` and
   does nothing.

So the first `make` assembles, and running it again straight away does
nothing. After you edit `uart_tx.asm`, the next `make` assembles again.
`touch uart_tx.asm` has the same effect: it updates the timestamp without
changing the contents, which is a handy way to force one rebuild.

Why list `tools/asm.py` when the command only reads the `.asm` file? Because
the output depends on the assembler too. When someone fixes an assembler bug,
every `.hex` is suddenly older than `asm.py`, so all of them are rebuilt. A
prerequisite you forget to list is a rebuild that silently does not happen.

## 3. Recipes: five things to know about the indented lines

**1. They must start with a TAB character, not spaces.** This is make's
best-known trap. If your editor turns the Tab key into spaces, you get:

```
Makefile:2: *** missing separator.  Stop.
```

The number is the line to fix. `cat -A Makefile` shows a real TAB as `^I`, so
you can see which lines have spaces instead.

**2. Make prints each line before running it.** That is why the command
appears in your terminal. A leading `@` hides it: `@echo done` prints only
`done`.

**3. Each line runs in its own new shell.** Anything a line changes in its
shell, such as the current directory or a shell variable, is gone by the next
line:

```make
bad:
	cd firmware
	pwd

good:
	cd firmware && pwd
```

In `bad`, `pwd` prints the directory make started in, because the `cd` happened
in a shell that has already exited. In `good`, both commands share one line and
one shell, so it prints `.../firmware`. `&&` also means "only run the second
command if the first succeeded".

**4. `$` belongs to make.** Before the shell sees a recipe line, make replaces
`$(NAME)` and `$x` with its own variables. To hand the shell a literal `$`,
write `$$`:

```make
list:
	for f in firmware/*.asm; do echo $$f; done
```

This prints each file name. With a single `$f`, make replaces `$f` with its
own (empty) variable `f`, so the shell receives `echo ;` and prints blank
lines.

**5. A failing line stops make.** If any command exits non-zero, make prints
an error, skips the rest, and exits non-zero itself. That is usually what you
want: do not run the tests if the assembler failed.

## 4. Variables

Variables stop you from repeating yourself, and they let someone change a
setting without editing the file. Read one with `$(NAME)`:

```make
ASM := python3 tools/asm.py

firmware/uart_tx.hex: firmware/uart_tx.asm tools/asm.py
	$(ASM) firmware/uart_tx.asm -o firmware/uart_tx.hex
```

There are four ways to assign, and cocotb Makefiles use all four:

| Written | Meaning | Use it for |
| --- | --- | --- |
| `X := value` | Work out the right-hand side now, once, and store the result. | Almost everything you write yourself. |
| `X = value` | Store the text as written and work it out each time `X` is used. | You will see it in templates. It usually behaves like `:=`. |
| `X ?= value` | Set `X` only if nothing else has set it already. | Defaults the user may override, like `SIM ?= icarus`. |
| `X += more` | Add a space and `more` to the end of `X`. | Building up lists of files or flags. |

`:=` and `=` only differ when the right-hand side mentions a variable that
changes later:

```make
Y  = late
A  = $(Y)
B := $(Y)
Y  = later
```

Here `$(A)` is `later`, because `A` re-reads `Y` whenever it is used, and
`$(B)` is `late`, because `B` copied `Y`'s value at its own line. Prefer `:=`
in new code: the value is what that line says, at that point in the file.

### Who wins when a variable is set in more than one place

Besides the Makefile, a variable can come from the command line or from the
shell's environment:

```sh
make SIM=verilator        # command line
SIM=verilator make        # environment, for this one command
```

| Set where | Wins over |
| --- | --- |
| Command line, `make X=...` | Every assignment in the Makefile. |
| Makefile, `X = ...` or `X := ...` | The environment. |
| Environment, `X=... make` | Only a Makefile `?=`. |

This is why our `test/Makefile` uses `?=` for `SIM`: both forms above work.
`SRC_DIR` is set with plain `=`, so `SRC_DIR=elsewhere make` is silently
ignored, while `make SRC_DIR=elsewhere` still takes effect.

### Trap: a comment at the end of a variable line

Make keeps the spaces before a `#` as part of the value. Verified:

```make
SIM ?= icarus   # comment
```

sets `SIM` to `icarus` followed by three spaces. Passing that to a command
is harmless, but a test such as `ifeq ($(SIM),icarus)` is then false. Put
comments on their own line above the assignment. (Our `test/Makefile` has
`FST ?= -fst # Use more efficient FST format`, copied from the Tiny Tapeout
template. It works because cocotb only passes `$(FST)` to `vvp` as an
argument.)

## 5. Pattern rules: one rule for every program

Writing a rule per program does not scale: five programs would need five
copies of the same two lines. A **pattern rule** uses `%` as a wildcard:

```make
firmware/%.hex: firmware/%.asm tools/asm.py
	python3 tools/asm.py $< -o $@
```

Read it as "any file `firmware/SOMETHING.hex` is made from
`firmware/SOMETHING.asm` and the assembler". When you ask for
`firmware/spi_master.hex`:

1. Make matches it against `firmware/%.hex`. The part that `%` stands for,
   called the **stem**, is `spi_master`.
2. It puts the stem into the prerequisites: `firmware/spi_master.asm` and
   `tools/asm.py`.
3. From here it is an ordinary rule, with the same timestamp check as in
   section 2.

The recipe cannot spell out file names, because they change with every
match. Make provides **automatic variables** for that, set fresh for each
match:

| Variable | Means | In the example |
| --- | --- | --- |
| `$@` | the target | `firmware/spi_master.hex` |
| `$<` | the first prerequisite | `firmware/spi_master.asm` |
| `$^` | all prerequisites, space-separated | `firmware/spi_master.asm tools/asm.py` |

This is why the order of prerequisites matters: `$<` is the `.asm` only because
it comes first.

## 6. Building everything at once

A pattern rule says how to make any `.hex`, but not which ones to make. Two
functions produce that list from the files that exist:

```make
SRCS  := $(wildcard firmware/*.asm)
HEXES := $(SRCS:.asm=.hex)

all: $(HEXES)
```

- `$(wildcard firmware/*.asm)` lists the matching files:
  `firmware/a.asm firmware/b.asm`.
- `$(SRCS:.asm=.hex)` is a **substitution reference**. It takes each word
  of `SRCS` and replaces a trailing `.asm` with `.hex`:
  `firmware/a.hex firmware/b.hex`.
- `all` is a rule with prerequisites but no recipe. Asking for `all` means
  "bring every `.hex` up to date". Make does that for each one through the
  pattern rule, and then has nothing left to do for `all` itself.

Make builds the **first target in the file** when you type plain `make`, so
put `all` first. Running it twice in a row, verified:

```
$ make
cp firmware/a.asm firmware/a.hex
cp firmware/b.asm firmware/b.hex
$ make
make: Nothing to be done for 'all'.
```

(`cp $< $@` was used as a stand-in for the assembler.)

## 7. Phony targets: names that are not files

`all`, `clean` and `test` name jobs, not files. Make does not know that. It
treats `clean` as a file called `clean` that has no prerequisites. If such a
file ever appears, it counts as up to date forever, and the recipe never
runs. Verified:

```
$ touch clean
$ make clean
make: 'clean' is up to date.
```

Declaring a target **phony** tells make "this is not a file, always run its
recipe when asked":

```make
.PHONY: all clean test
```

Put this line in every Makefile that has jobs like these.

## 8. Two phases: read the file, then build

Make works in two phases, and several features only make sense once you know
this:

1. **Read phase.** Make reads the whole Makefile from top to bottom. It sets
   variables, evaluates conditionals, runs `$(shell ...)` and `$(info ...)`,
   and pulls in `include`d files. Nothing is built yet.
2. **Build phase.** With the complete list of rules in hand, make works out
   what is out of date and runs those recipes.

Conditionals belong to the read phase. They decide which lines of the
Makefile exist at all, before anything is built. From our `test/Makefile`:

```make
ifneq ($(GATES),yes)
SIM_BUILD = sim_build/rtl
VERILOG_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))
else
SIM_BUILD = sim_build/gl
VERILOG_SOURCES += $(PWD)/gate_level_netlist.v
endif
```

`ifneq (a,b)` means "if a is not equal to b". Normally `GATES` is empty, so
the first branch is kept: an RTL simulation of our own Verilog. `make
GATES=yes` keeps the second branch instead, which simulates the gate-level
netlist that the hardening flow produced (the real file also adds the IHP
cell models).

Three functions that also run in the read phase:

- `$(addprefix ../src/,a.v b.v)` puts the prefix on each word:
  `../src/a.v ../src/b.v`.
- `$(shell cmd)` runs a shell command and pastes its output in place.
- `$(info text)` prints text while the file is read. Add
  `$(info SRC_DIR=$(SRC_DIR))` anywhere to see what a variable holds.

Last, `include` pastes another makefile in at that point:

```make
include $(shell cocotb-config --makefiles)/Makefile.sim
```

`cocotb-config --makefiles` prints the folder where cocotb keeps its
makefiles. `Makefile.sim` there contains the real rules: how to compile with
Icarus, how to run the simulation with cocotb attached, and `clean`. Those
rules read the variables we set (`SIM`, `TOPLEVEL`, `VERILOG_SOURCES`,
`COCOTB_TEST_MODULES` and others). That is why our file is almost all
variables and has no rules of its own: we fill in the settings and cocotb
supplies the machinery. It is also why the `include` must come last, after
every variable it reads.

## 9. Our `test/Makefile`, block by block

**Defaults** that you can override from the command line:

```make
SIM ?= icarus
FST ?= -fst
TOPLEVEL_LANG ?= verilog
```

`SIM` picks the simulator, `FST` picks the waveform format Icarus writes
(FST is smaller than VCD), and `TOPLEVEL_LANG` says the top module is
Verilog.

**Where our sources are:**

```make
SRC_DIR = $(PWD)/../src
PROJECT_SOURCES = project.v uart_tx.v
```

`$(PWD)` is the directory you ran `make` from (see section 10 for the catch).
`PROJECT_SOURCES` must list the same files as `source_files` in `info.yaml`
([tutorial-yaml.md](tutorial-yaml.md)). If the lists differ, the tests
simulate one design and the chip is built from another.

**RTL or gate level:** the `ifneq ($(GATES),yes)` block from section 8.

**The rest:**

```make
COMPILE_ARGS += -I$(SRC_DIR)
VERILOG_SOURCES += $(PWD)/tb.v
TOPLEVEL = tb
COCOTB_TEST_MODULES = test
include $(shell cocotb-config --makefiles)/Makefile.sim
```

- `-I$(SRC_DIR)` lets a testbench `` `include `` files from `src/`.
- `tb.v` is the Verilog wrapper the tests drive. It instantiates our design
  and dumps waveforms to `tb.fst`.
- `TOPLEVEL = tb` names the top module of the simulation.
- `COCOTB_TEST_MODULES = test` means "run the tests in `test.py`". Use
  commas to list several modules, without the `.py`.

**What happens when you type `make` in `test/`:**

1. The read phase sets all of the above and includes cocotb's rules.
2. Icarus compiles `tb.v` and the sources into `sim_build/rtl/`. This step
   only reruns when a Verilog file changes. Verified: a second `make` with
   nothing changed skips the compile.
3. The simulation runs with cocotb attached. cocotb finds every
   `@cocotb.test()` function in `test.py` and runs them one after another.
   This step runs on every `make`.
4. cocotb prints a summary table (`TESTS=2 PASS=1 FAIL=1 ...`) and writes
   `results.xml`.

**Commands you will use** (all inside `test/`):

```sh
make                                   # all tests in test.py
make clean && make                     # throw away sim_build/ and start fresh
make GATES=yes                         # gate-level sim (needs gate_level_netlist.v from CI)
COCOTB_TEST_FILTER=test_uart make      # only tests whose name matches this regular expression
make COCOTB_TEST_MODULES=test_uart     # run test/test_uart.py instead of test.py
python -m cocotb_tools.check_results results.xml   # exit 1 if results.xml has a failure
```

**Did the tests pass?** With cocotb 2.0.1, `make` itself exits non-zero (2)
when any test fails. Verified with a two-test bench in which one test fails:
`make` exited 2 and `check_results` exited 1. With all tests passing, both
exited 0. Our CI workflow (`.github/workflows/test.yaml`) still says "make
will return success even if the tests fail". That was true of older cocotb
versions, and the extra `check_results` step does no harm, so leave it. Locally,
`echo $?` straight after `make` is enough.

**Adding a source file:** put `core.v` in `src/`, then add it to
`PROJECT_SOURCES` here *and* to `source_files` in `info.yaml`.

## 10. Warning: `$(PWD)` and `make -C`

`make -C dir` means "change into `dir`, then run make there". It is the usual
way for one Makefile to run another. With our `test/Makefile` it breaks
because of where `PWD` comes from:

- `PWD` is set by your **shell** whenever you `cd`. Make inherits it from the
  environment and does not update it.
- `make -C test` changes directory inside make, without going through the
  shell. `PWD` still holds the directory you started in.
- `CURDIR` is make's own variable, and make always sets it to the real
  current directory.

Verified, with a sub-makefile that prints both:

```
cd sub && $(MAKE) show    ->  sub sees PWD=.../mk/sub   CURDIR=.../mk/sub
$(MAKE) -C sub show       ->  sub sees PWD=.../mk       CURDIR=.../mk/sub
```

Our `SRC_DIR = $(PWD)/../src` therefore points one directory too high when
the Makefile is run as `make -C test` from the repo root. There are two fixes:

- Run it as `cd test && $(MAKE)`, which is what CI does.
- Change the Makefile to `$(CURDIR)`.

The Tiny Tapeout template ships with `$(PWD)`, so we keep `cd test && make`
unless we decide to change it.

## 11. A root Makefile for firmware (once `tools/asm.py` works)

This is a proposal; it is not in the repo yet. Every line is something covered
above:

```make
ASM   := python3 tools/asm.py
SRCS  := $(wildcard firmware/*.asm)
HEXES := $(SRCS:.asm=.hex)

all: $(HEXES)

firmware/%.hex: firmware/%.asm tools/asm.py
	$(ASM) $< -o $@

test: $(HEXES)
	cd test && $(MAKE)

clean:
	rm -f $(HEXES)
	cd test && $(MAKE) clean

.PHONY: all test clean
```

- `all` comes first, so plain `make` assembles every program (sections 5 and 6).
- `test` depends on the `.hex` files. Running `make test` therefore
  reassembles only the programs that changed and then runs the simulation.
- The recipes use `cd test && ...` on one line (section 3, point 3) and
  avoid `make -C` (section 10).
- Inside a recipe, use `$(MAKE)` rather than plain `make`. It runs the same
  make binary and passes along flags such as `-n` (dry run) and `-j` (parallel).
  One consequence: under `make -n`, lines containing `$(MAKE)` still run, so
  the dry run can reach the inner make, which then does its own dry run.

## 12. When a Makefile does something unexpected

| Command | Use it when |
| --- | --- |
| `make -n` | You want to see what would run without running it (a dry run). Lines with `$(MAKE)` are the exception: they run, passing `-n` down. |
| `make -B` | You suspect a stale file. It rebuilds everything, ignoring timestamps. |
| `make -d \| less` | Something did or did not rebuild and you want to know why. It explains every timestamp decision, at great length. |
| `make -p \| less` | You want to see every variable and rule after the read phase, including the ones cocotb defines. |
| `$(info X=$(X))` | You want to know what one variable holds. Add the line, run `make`, and the value prints first. |

## 13. Exercises (about 20 minutes, in a scratch directory inside WSL)

1. Create `firmware/a.asm` and `firmware/b.asm` with any text in them. Write
   the Makefile from section 11 without the `test` target and without the
   `cd test` line in `clean`, using `cp $< $@` as the recipe instead of the
   assembler. Run `make` twice. The first run
   prints two `cp` lines; the second prints `make: Nothing to be done for 'all'.`
2. `touch firmware/a.asm` and run `make`. Only `a.hex` should be rebuilt.
   Then `touch` the Makefile itself and run again. Nothing rebuilds. Why?
   (Is the Makefile a prerequisite?)
3. Replace one recipe TAB with spaces and read the error. Find the line with
   `cat -A Makefile`.
4. Run `make -n clean`. You see the `rm` command, but nothing is deleted.
5. `touch clean`, then run `make clean` with and without the `.PHONY` line.
6. Add `$(info HEXES=$(HEXES))` and run `make`. Then add a `c.asm` and run
   it again. The list grows, because `wildcard` runs fresh in every read phase.
7. In `test/`, run `make`, then `echo $?`. Then make one assertion in
   `test.py` fail on purpose, and run both again. Undo the change afterwards.
