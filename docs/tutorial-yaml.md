# YAML in 30 minutes, for this repo

YAML is a text format for structured data: maps (key to value), lists, and
plain values. Here it shows up in two places:

| File | Read by | What breaks if it is wrong |
| --- | --- | --- |
| `info.yaml` | Tiny Tapeout's GDS action and docs builder | the GDS flow cannot find the top module or source files |
| `.github/workflows/*.yaml` | GitHub Actions | CI does not run, or runs the wrong steps |

Every example below was checked with PyYAML 6 (`python -c "import yaml"`).

## 1. The three building blocks

```yaml
# A comment runs from # to the end of the line.

title: Protocol Emulator        # map entry: key, colon, SPACE, value
tiles: "6x4"                    # quoted string
clock_hz: 50000000              # integer

source_files:                   # a key whose value is a list
  - project.v                   # list item: dash, space, value
  - uart_tx.v

project:                        # a key whose value is another map
  author: Youssef Nassar
  language: Verilog
```

As Python this is:

```python
{'title': 'Protocol Emulator', 'tiles': '6x4', 'clock_hz': 50000000,
 'source_files': ['project.v', 'uart_tx.v'],
 'project': {'author': 'Youssef Nassar', 'language': 'Verilog'}}
```

The rules:

1. **Indentation is the structure.** Children are indented further than their
   parent. Two spaces is the convention. Siblings must line up exactly.
2. **Spaces only, never tabs.** A tab anywhere in the indentation is an error.
   Set your editor to insert spaces in `.yaml` files.
3. **`key: value` needs the space after the colon.** `key:value` is one
   string, not a map entry.

## 2. Inline (flow) style

Same data, written on one line, JSON-like:

```yaml
on: [push, workflow_dispatch]        # list
with: {python-version: '3.11'}       # map
```

`lint.yaml` and `test.yaml` use `on: [push, workflow_dispatch]`. Indented style
and inline style mean the same thing, so use whichever reads better.

## 3. Multi-line strings

Workflow `run:` steps use these:

```yaml
run: |              # literal block: newlines are kept, so each line is a shell command
  cd test
  make clean
  make

summary: >          # folded block: newlines become spaces, one long line
  This is one
  long sentence.
```

`|` produces `"cd test\nmake clean\nmake\n"`. `>` produces
`"This is one long sentence.\n"`. For shell commands you almost always want `|`.

## 4. Gotchas that bite (verified)

YAML guesses types from unquoted values. PyYAML follows YAML 1.1, which
guesses aggressively:

| You write | You get | Fix |
| --- | --- | --- |
| `answer: no` | `False` (also `yes`, `on`, `off`, `y`, `n`) | `answer: "no"` |
| `python-version: 3.10` | `3.1`, a float | `python-version: '3.10'` (that is why `test.yaml` quotes `'3.11'`) |
| `code: 010` | `8`, octal | `code: "010"` |
| `time: 12:30` | `750`, base 60 | `time: "12:30"` |
| `empty: ~` or `empty:` | `None` | `empty: ""` if you want an empty string |
| `on:` as a key | `True` as the key, in PyYAML | nothing: GitHub's parser treats it as the string `on` |

**Rule of thumb:** if a value is not a plain number and not obviously a word,
quote it. Quoting never hurts.

Single quotes `'...'` are literal (write `''` for a `'`). Double quotes
`"..."` support escapes like `\n`.

## 5. Reading our real files

### `info.yaml`

```yaml
project:
  title:        "Protocol Emulator"
  tiles: "6x4"                     # quoted: guards against type guessing
  top_module:  "tt_um_prmtvnassar_protocol_emulator"   # must match src/project.v
  source_files:
    - "project.v"
    - "uart_tx.v"
pinout:
  ui[0]: "DATA[0] (LSB)"           # brackets are fine inside a plain key
yaml_version: 6                    # "Do not change!"
```

Extra spaces after `title:` are allowed. Only the indentation at the start of
the line matters.

**The repo-specific trap:** a new Verilog file in `src/` must be added to
**two** lists, `source_files` here (for the GDS flow) and `PROJECT_SOURCES`
in `test/Makefile` (for cocotb). Miss the first and hardening fails or silently
leaves the module out. Miss the second and simulation cannot find the
module. See [tutorial-make.md](tutorial-make.md).

### A workflow: `.github/workflows/lint.yaml`

```yaml
name: lint                          # name shown in the Actions tab

on: [push, workflow_dispatch]       # triggers: every push, plus a manual "Run workflow" button

jobs:                               # map of jobs; jobs run in parallel unless `needs:` says otherwise
  lint:                             # job id (your choice)
    runs-on: ubuntu-24.04           # fresh VM for this job
    steps:                          # list, run in order; each item is a map
      - name: Checkout repo
        uses: actions/checkout@v6   # `uses:` runs a published action

      - name: Install Verilator
        run: sudo apt-get update && sudo apt-get install -y verilator   # `run:` runs shell

      - name: Lint the RTL listed in info.yaml
        run: bash tools/lint.sh
```

How to read a step: `- name:` starts a new list item (a map). `uses:` and `run:`
belong to that same map because they are indented to line up with `name`.

`gds.yaml` adds `needs: gds` (the `precheck` and `gl_test` jobs wait for the
`gds` job) and `with:` (parameters for an action, e.g. `pdk: ihp-sg13cmos5l`).
`fpga.yaml` uses `branches: none` under `push:` to turn off automatic runs.

## 6. Checking a file before you push

Parse it locally. Any syntax error prints the line and column:

```sh
python -c "import sys, yaml; [yaml.safe_load(open(f)) for f in sys.argv[1:]]; print('YAML OK')" info.yaml .github/workflows/*.yaml
```

Error messages you will see:

| Message | Usual cause |
| --- | --- |
| `while scanning for the next token` ... `found character '\t' that cannot start any token` | a tab in the indentation |
| `mapping values are not allowed here` | bad indentation, or `key: value: value` on one line |
| `while parsing a flow sequence` | an unclosed `[` or `{` |

To print what YAML actually understood (useful for gotchas):

```sh
python -c "import yaml, pprint; pprint.pprint(yaml.safe_load(open('info.yaml')))"
```

A file can be valid YAML and still be a wrong workflow (a misspelled key like
`step:` is silently ignored). After pushing a workflow change, look at the
Actions tab and confirm the job actually ran the steps.

## 7. Exercises (10 minutes)

1. Run the check in section 6. It should print `YAML OK`.
2. In a scratch copy, change `tiles: "6x4"` to `tiles: 6x4` and print the
   result. It is still a string. Then try `x: 1e3`, `y: 1.0e3` and
   `z: 1.0e+3`. Which become numbers? (Answer: only `z`. PyYAML's YAML 1.1
   rules need both a dot and a signed exponent. Another reason to quote.)
3. Write a workflow step that runs `python tools/asm.py firmware/uart_tx.asm`
   using a `run: |` block, after a checkout step. Parse it with section 6.
4. Add a fake `- "core.v"` to `source_files` in a scratch copy, and say which
   other file needs the same change.
