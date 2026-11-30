#!/bin/sh
cd "$(dirname "$0")/.."
for a in "Make me a widget with the game 2048" \
  "Make a widget to try queries: SQL in, the CLI's generated signatures out" \
  "Make a regression board widget: every test/*.sql through the CLI against test/out" \
  "можешь сделать виджет чтобы можно было подключиться к локальной бд и видеть таблицы" \
  "a widget showing recent commits and who changed which file" \
  "show my agents and their budget" \
  "Query Catalog: every named query (-- [sqlgg] name=...) in the .sql files with its parameters, file and line" \
  "сделай виджет todomvc" \
  "виджет: доска регрессий — test/*.sql через cli.exe -gen xml против test/out/*.xml"; do
  echo "== $a"
  ./_build/default/scratchbrief/show.exe scratchbrief/mods "$a"
done
