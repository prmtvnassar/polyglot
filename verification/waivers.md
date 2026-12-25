# Waivers

A hole in the checks may stay open only with a row here. The reason must be something a reader can check.
`verification/report.js` reads this table; a hole without a row means NOT VERIFIED.

Hole names: `stage:<name>` (a skipped stage), `bin:<instruction form>`, `line:<line of src/polyglot_core.v>`,
`mutant:<id>` (as printed by `node verification/mutate.js --list`).

| Hole | Reason |
| --- | --- |
