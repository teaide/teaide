# Spike, check 5: the speed of the teagent interpreter

## Method

- teagent `8276f59` (jongleb/teagent), a copy of the repository in a temporary folder. The bench executable lives inside the copy, because teagent's libraries have no `public_name`. Native build, `--profile release`, OCaml 5.4 without flambda, Apple M5.
- `Widget.elm` and `Bus.elm` are loaded as skills; `Main.elm` is `main = succeed view`. `view` sorts by branch, counts three figures with `List.filter` + `List.length`, does a `case` on `Maybe AgentInfo`, draws a gauge and a status, and builds strings with `++` and `String.fromInt`.
- `bench.ml`: compile and `Interp.load` once, build the rows in OCaml (`Value.V_record`, random data with a fixed seed), then 1 warm-up and N recomputations. A recomputation is `Interp.apply`, or `Interp.apply` + `Value.to_json` + `Yojson.Safe.to_string`. Steps are found by binary search on `~budget` over a fresh `load`, because the step counter is not exposed.
- Run in the copy: `dune build --profile release ./widgetbench/bench.exe && ./_build/default/widgetbench/bench.exe widgetbench <rows> <runs>` (the `widgetbench` folder is this folder).

## Results (ms per recomputation)

| Rows | Runs | Steps | JSON | apply: min / median / p95 / max | apply+JSON: median / p95 |
| --- | --- | --- | --- | --- | --- |
| 200 | 400 ×3 | 80,749 | 145 KB | 30–32 / 36–41 / 52–84 / 235–409 | 37–42 / 53–86 |
| 1000 | 20 | 498,508 | 727 KB | 1587 / 1841 / 3275 / 3275 | 1847 / 3283 |

Growth is quadratic: 10 → 100 rows take 0.28 → 13 ms with a linear number of steps (~400 per row).

Profiling found the cause: on every call of a global function (`B_call`, `B_partial`) `Interp` runs all arguments through `Value.plain`, walking and copying them whole only to recognise `Agent.hole`. `List.sortBy` (merge sort in Elm) passes whole lists of rows down its recursion. An experiment in the copy (`experiment-skip-plain.diff`: `plain` only for `Agent.hole`) gave 200 rows in 9 ms median / 19 ms p95, and 1000 rows in 51 / 168 ms. The remaining time goes to name lookups in a `Map` with string keys, hashing global names, and GC.

## Verdict

**Failed.** A median of 36–41 ms takes 75–80 % of a core at 20 recomputations a second, p95 goes past 50 ms, and GC pauses reach 0.4 s. With the one `plain` fix the check passes with room to spare for 200 rows, but not for 1000.

## What teagent/Dartea needs (requests to the author)

1. Do not call `Value.plain` on the arguments of every `B_call`/`B_partial`; check for `Agent.hole` by name before evaluating the arguments. Today a call costs in proportion to its arguments' size, and a `view` over a list becomes quadratic.
2. A step budget per call: `Interp.apply ~budget` that returns the steps spent. Today the budget is shared by the whole `load` and only goes down, so a per-recomputation limit (section 8) is possible only by reloading the program.
3. Access to a declaration by name (`Interp.lookup : t -> string -> Value.t`), so the core can take `view` without wrapping it in `main = succeed view`.
4. Public libraries (`public_name` on `lang`, `interp`, `value`), so TeaIDE's core can link teagent instead of keeping a copy.
5. A compact serialisation of the result. `Value.to_json` tags every value (`{"number":…}`, `{"constr":{…}}`) and gives ~730 bytes per row, while `widget.patch` needs a diff of two `Value.t` trees.
6. A faster `term`: resolve variable and global names at load time instead of looking them up in a `Map`/`Hashtbl` on every step.

A note on the spec: `Tone.Ok` clashes with `Result.Ok` under `import Widget exposing (..)`, and the compiler demands `Widget.Ok`. The constructor should be renamed.
