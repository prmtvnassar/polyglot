#!/usr/bin/env bash
# The verification loop's script side: runs every check we have on the engine, one stage per method, and
# records a number for each. The agent side (.claude/agents/verifier.md) reads the results, explains
# every failure and closes every hole. Run it in Linux or WSL from anywhere in the repository.
#
#   bash verification/verify.sh quick    about 1 minute: after every edit
#   bash verification/verify.sh full     about 10 minutes: before every push; rewrites docs/verification.md
#   bash verification/verify.sh deep     an hour or more: overnight; far more random programs, every mutant
#
# Needs node, iverilog and verilator. The proof stages need the OSS CAD Suite (sby, yosys, yices): it is
# found on the PATH, or in ~/oss-cad-suite, or the stages are reported as SKIPPED.
# Results: run/verify/<size>/ (never committed). Exit code 0 only if every gate is met.
set -uo pipefail
size=${1:-quick}
case $size in quick|full|deep) ;; *) echo "usage: bash verification/verify.sh quick|full|deep"; exit 2;; esac
root=$(cd "$(dirname "$0")/.." && pwd); cd "$root"
out=$root/run/verify/$size; rm -rf "$out"; mkdir -p "$out/logs"     # one folder per size, so a quick run never wipes a full one
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
core=$root/src/polyglot_core.v
formal=$root/verification/formal
spec=""; [ -f "$formal/isa_spec.v" ] && spec=$formal/isa_spec.v

# sizes:            quick  full   deep
pick() { case $size in quick) echo "$1";; full) echo "$2";; deep) echo "$3";; esac; }
n_random=$(pick 400 3000 50000)        # random programs in test/run.sh (Icarus)
n_broken=$(pick 200 200 1000)          # random programs tried against each hand-written broken copy
n_simcheck=$(pick 150 2000 20000)      # random programs in simcheck.js
n_mutants=$(pick 0 80 0)               # mutants tried (0 with deep = all of them)
depth_bmc=$(pick 24 40 80)

# The OSS CAD Suite is only put on the PATH for the proof stages, so the other stages use the same
# tools as test/run.sh and GitHub CI.
suite() { if ! command -v sby >/dev/null && [ -f "$HOME/oss-cad-suite/environment" ]; then source "$HOME/oss-cad-suite/environment"; fi; command -v sby >/dev/null; }

fail=0
# stage <name> <method> <command...>: runs the command, keeps its log, records PASS, FAIL or SKIPPED.
# The command's last line that starts with "RESULT " becomes the numbers shown in the report.
stage() {
  local name=$1 method=$2; shift 2
  local t0=$SECONDS status
  printf '== %-12s %s\n' "$name" "$method"
  ( "$@" ) > "$out/logs/$name.log" 2>&1; local rc=$?     # in its own shell: one stage's PATH never reaches the next
  if [ $rc -eq 0 ]; then status=PASS; elif [ $rc -eq 77 ]; then status=SKIPPED; else status=FAIL; fail=1; fi
  local numbers; numbers=$(grep '^RESULT ' "$out/logs/$name.log" | tail -1 | cut -c8-)
  printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$method" "$status" "$((SECONDS - t0))" "$numbers" >> "$out/results.tsv"
  printf '   %-8s %3ss  %s\n' "$status" "$((SECONDS - t0))" "$numbers"
  [ "$status" = FAIL ] && tail -15 "$out/logs/$name.log" | sed 's/^/   | /'
  return 0
}

s_lint() {
  verilator --lint-only -Wall --top-module polyglot_core "$core" || return 1
  verilator --lint-only -Wall src/pin_sync.v || return 1
  bash tools/lint.sh || return 1
  echo "RESULT no warnings in 3 files (Verilator -Wall)"
}
s_suite() {
  RANDOM_PROGRAMS=$n_random BROKEN_PROGRAMS=$n_broken bash test/run.sh || return 1
  echo "RESULT $(grep -o '[0-9]* of [0-9]* deliberately broken copies' "$out/logs/suite.log" | sed 's/ deliberately//') caught; $n_random random programs and every firmware program match on Icarus"
}
s_simcheck() {   # $1 = icarus or verilator
  node verification/simcheck.js --sim "$1" --random "$n_simcheck" $([ "$size" = quick ] && echo --no-protocols) --out "$out/simcheck-$1.json"; local rc=$?
  node -e 'const r=require(process.argv[1]);console.log(`RESULT ${r.cases} cases, ${r.ticks} ticks, ${r.mismatches} mismatches, ${Object.keys(r.brokenRules).length} rules broken; ${r.binsHit} of ${r.bins} instruction forms`+(r.lines?`; ${r.lines.points-r.lines.missed.length} of ${r.lines.points} line points`:""))' "$out/simcheck-$1.json"
  return $rc
}
s_protocols() {
  node verification/run.js $([ "$size" = full ] && echo --quick) > "$tmp/p.log" 2>&1 || { tail -20 "$tmp/p.log"; return 1; }
  tail -3 "$tmp/p.log"
  PIN_LAT=early node verification/run.js --quick > "$tmp/pe.log" 2>&1 || { echo "with pins seen as early as the chip can:"; grep -i fail "$tmp/pe.log" | head; return 1; }
  node verification/verilog.js || return 1
  echo "RESULT $(grep -o '[0-9]* of [0-9]* programs pass' "$tmp/p.log") against device models, at the latest and the earliest pin delay of the chip; all match the Verilog tick by tick"
}
s_encodings() {
  [ -f verification/spec_encodings.json ] || return 77
  node -e '
    const E=require("./tools/engine.js"), ex=require("./verification/spec_encodings.json"); let bad=0;
    for (const e of ex) { const p=E.assemble(e.src), got=p.words.map(w=>w.toString(16).toUpperCase().padStart(4,"0")).join(" ");
      if (p.errors.length || got!==e.words.join(" ")) { bad++; console.log("DIFFERS ("+e.from+"):\n"+e.src+"\n  document: "+e.words.join(" ")+"\n  assembler: "+(p.errors.join("; ")||got)); } }
    console.log(`RESULT ${ex.length-bad} of ${ex.length} examples worked out from docs/isa.md assemble to the same words`); process.exit(bad?1:0)'
}
checked_core() {   # the engine with the rules included, in $1
  mkdir -p "$1"
  awk '{l[NR]=$0} END{for(i=NR;i>=1;i--) if(l[i] ~ /^endmodule/){e=i;break}; for(i=1;i<=NR;i++){ if(i==e) print "`include \"engine_props.vh\""; print l[i]}}' "$core" > "$1/checked_core.v"
  cp "$formal/engine_props.vh" "$1/"; [ -n "$spec" ] && cp "$spec" "$1/"
}
s_formal() {
  suite || { echo "RESULT sby not found"; return 77; }
  local d=$tmp/formal; checked_core "$d"
  sed -e "s/DEFINES/$([ -n "$spec" ] && echo -DF_SPEC)/" -e "s/SPECFILES\?/$([ -n "$spec" ] && echo isa_spec.v)/" -e "s/^bmc: depth .*/bmc: depth $depth_bmc/" "$formal/engine.sby" > "$d/engine.sby"
  (cd "$d" && sby -f engine.sby) > "$tmp/f.log" 2>&1; local rc=$?
  grep -E 'DONE|failed assertion|Unreached cover|summary: (successful|engine_0 \(.*returned)' "$tmp/f.log" | sed 's/^SBY [0-9: ]*//'
  local rules reach reached
  rules=$(grep -c 'F_RULE(' "$formal/engine_props.vh"); [ -z "$spec" ] && rules=$((rules - 20)); rules=$((rules - 2))   # less the two macro lines
  reach=$(grep -c 'F_REACH(r_' "$formal/engine_props.vh"); reached=$(grep 'Reached cover statement' "$tmp/f.log" | sed 's/.*: //' | sort -u | wc -l)
  mkdir -p "$out/formal"; for t in prove bmc cover; do [ -d "$d/engine_$t/engine_0" ] && cp -r "$d/engine_$t/engine_0" "$out/formal/$t" 2>/dev/null; done
  grep -h 'failed assertion' "$tmp/f.log" | sed 's/.*failed assertion polyglot_core\.\([a-z_0-9]*\).*/\1/' | sort -u > "$out/formal/failed_rules.txt"
  [ $rc -eq 0 ] || { echo "RESULT NOT PROVEN: $(paste -sd' ' "$out/formal/failed_rules.txt") failed (of $rules rules); $reached of $reach reach points reached"; return 1; }
  echo "RESULT $rules rules proven for every program, state and input$([ -n "$spec" ] && echo ', including every register against isa_spec.v'); $reached of $reach reach points reached"
  [ "$reached" = "$reach" ]
}
s_equiv() {
  suite || { echo "RESULT yosys from the OSS CAD Suite not found"; return 77; }
  local d=$tmp/equiv; mkdir -p "$d"; cp "$core" "$d/core.v"
  (cd "$d" && yosys -q -l eq.log "$formal/equiv.ys") || { tail -20 "$d/eq.log"; return 1; }
  echo "RESULT $(grep -o 'Found [0-9]* \$equiv cells' "$d/eq.log" | tail -1 | grep -o '[0-9]*') points (every flip-flop and output) proven equal between the Verilog and its synthesized gates"
}
s_mutants() {
  suite || true
  node verification/mutate.js $([ "$n_mutants" != 0 ] && echo --max "$n_mutants") --out "$out/mutants.json" || return 1
  node -e 'const r=require(process.argv[1]);console.log(`RESULT ${r.tried} mutants tried of ${r.possible}: ${r.caughtByLockstep} caught by lockstep, ${r.caughtBySimcheck} more by simcheck, ${r.caughtByRules} more by the proofs, ${r.survivors.length} survived`)' "$out/mutants.json"
}
s_proofs() {   # the same edits, judged by the formal proofs alone: shows the proofs can fail, and on what
  suite || { echo "RESULT sby not found"; return 77; }
  node verification/mutate.js --proofs-only --out "$out/mutants-proofs.json" || return 1
  node -e 'const r=require(process.argv[1]);console.log(`RESULT ${r.caughtByRules} of ${r.tried} mutants caught by the proofs alone, with no simulation; ${Object.keys(r.byRule).length} different rules caught them`)' "$out/mutants-proofs.json"
}
s_chip() {
  # Use the first Python environment that has cocotb: $VERIFY_VENV, then any under ~/.venvs.
  local venv="" v
  for v in ${VERIFY_VENV:-} "$HOME"/.venvs/*; do [ -x "$v/bin/python" ] && "$v/bin/python" -c 'import cocotb' 2>/dev/null && { venv=$v; break; }; done
  [ -n "$venv" ] || { echo "RESULT no Python environment with cocotb found (set VERIFY_VENV, or see ref-only-learning/engine-explained.md Part 9)"; return 77; }
  # shellcheck disable=SC1091
  source "$venv/bin/activate"
  PATH=$(printf %s "$PATH" | tr ':' '\n' | grep -v oss-cad-suite | paste -sd:)   # cocotb needs the system iverilog: the suite's own aborts with it
  (cd test && make -B > "$tmp/chip.log" 2>&1 && python -m cocotb_tools.check_results results.xml) || { tail -20 "$tmp/chip.log"; return 1; }
  echo "RESULT $(grep -o 'TESTS=[0-9]* PASS=[0-9]* FAIL=[0-9]*' "$tmp/chip.log" | tail -1) through the chip pins and the loader (cocotb)"
}

echo "verify $size: $(git rev-parse --short HEAD 2>/dev/null)$(git diff --quiet HEAD -- src tools test verification 2>/dev/null || echo ' + uncommitted changes')"
stage lint       "Lint"                                   s_lint
stage suite      "Lockstep on Icarus, hand-written broken copies, control, pin cleaning"  s_suite
stage simcheck   "Second lockstep with live rules and functional coverage (Icarus)"       s_simcheck icarus
stage formal     "Formal proof of the rules (SymbiYosys)" s_formal
stage encodings  "Assembler against examples from docs/isa.md"                            s_encodings
if [ "$size" != quick ]; then
  stage verilator  "Lockstep on a second simulator with line coverage (Verilator)"        s_simcheck verilator
  stage protocols  "100 protocol programs against device models, then on the Verilog"     s_protocols
  stage equiv      "Equivalence of the Verilog and its synthesized gates (Yosys)"         s_equiv
  stage mutants    "Automatic mutants of the Verilog"     s_mutants
  stage proofs     "Every mutant against the formal proofs alone"                          s_proofs
  stage chip       "Whole chip through its pins (cocotb)" s_chip
fi
git rev-parse --short HEAD > "$out/commit.txt" 2>/dev/null; git diff --quiet HEAD -- src tools test verification 2>/dev/null || echo dirty >> "$out/commit.txt"
echo "$size" > "$out/size.txt"
node verification/report.js "$out" $([ "$size" != quick ] && echo --write) || fail=1
exit $fail
