

```
eval $(opam env --switch=test54 --set-switch)
export DARTEA=~/Home/dartea/_build/default/bin/main.exe

(cd shell && IBM_TELEMETRY_DISABLED=true npm install && npm run kit)   # кит Web Awesome и x-diff; после смены elements/ или версий
dune test                    # тесты ядра
dune exec teaide -- ~/some/project
```



```
cd test/e2e && npm install && node shell.mjs
```



```
dune exec test/sandbox/sandbox.exe -- /tmp/teaide-play _build/default/shell/www
```



## Демо
```
git submodule update --init --recursive   # vendor/teagent и его vendor/dartea
dune build @default
demo/check.sh demo/widgets/*.elm   # собирается ли каждый виджет
```
