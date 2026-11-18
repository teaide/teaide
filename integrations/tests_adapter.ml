let discover project = Tests_dune.discover project @ Tests_node.discover project @ Tests_python.discover project @ Tests_junit.discover project

let command project (suite : Tests_case.suite) pick ~reports watch coverage =
  match suite.runner with
  | Dune_test _ | Dune_inline _ -> Tests_dune.command suite watch
  | Vitest | Jest | Playwright -> Tests_node.command project suite pick ~reports watch coverage
  | Pytest -> Tests_python.command project suite pick ~reports watch
  | Gradle | Maven -> Tests_junit.command project suite watch

let read project (suite : Tests_case.suite) ~reports ~since ~output ending =
  match suite.runner with
  | Dune_test _ | Dune_inline _ -> Tests_dune.read project suite ~output ending
  | Vitest | Jest | Playwright -> Tests_node.read project suite ~reports ~output
  | Pytest -> Tests_python.read project suite ~reports ~output
  | Gradle | Maven -> (Tests_junit.read project suite ~since, 0)

let narrowed (suite : Tests_case.suite) (pick : Tests_case.pick) =
  match suite.runner with Dune_test _ | Dune_inline _ | Gradle | Maven -> Tests_case.Everything | Vitest | Jest | Playwright | Pytest -> pick
