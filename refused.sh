#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
export PATH="$HOME/.blood/bin:$PATH"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/.blood"
cp -r pkg workspace.blood package.lock "$work"
cp -r .blood/pkgs "$work/.blood/pkgs"
rm -f "$work"/pkg/core/*_tests.blood

refused() {
  printf 'namespace pgkit.core\n\n%s\n' "$2" >"$work/pkg/core/case.blood"
  local told
  if told=$(cd "$work" && blood check pkg/core 2>&1); then
    echo "refused: accepted a type that should fail with: $1" >&2
    exit 1
  fi
  if [[ "$told" != *"$1"* ]]; then
    printf 'refused: expected: %s\n%s\n' "$1" "$told" >&2
    exit 1
  fi
}

refused 'Row needs @pgkit.core.Row(table:' '@derive(Row) pub struct A { pub a: i64 }'
refused 'two fields hold the column a' '@derive(Row) @pgkit.core.Row(table: "a") pub struct A { pub a: i64, @pgkit.core.Row(column: "a") pub b: i64 }'
refused 'a generated column has no default' '@derive(Row) @pgkit.core.Row(table: "a") pub struct A { @pgkit.core.Row(default: true, generated: true) pub a: i64 }'
refused 'numbered 1, 2 and so on' '@derive(Row) @pgkit.core.Row(table: "a") pub struct A { @pgkit.core.Row(key: 2) pub a: i64 }'
refused 'numbered 1, 2 and so on' '@derive(Row) @pgkit.core.Row(table: "a") pub struct A { @pgkit.core.Row(key: 1) pub a: i64, @pgkit.core.Row(key: 1) pub b: i64 }'
refused 'Keyed needs a field' '@derive(Row, Keyed) @pgkit.core.Row(table: "a") pub struct A { pub a: i64 }'
refused 'New needs a field' '@derive(Row, New) @pgkit.core.Row(table: "a") pub struct A { pub a: i64 }'
refused 'a table row is a struct' '@derive(Row) @pgkit.core.Row(table: "a") pub enum A { B }'
refused 'no impl' '@derive(Row) @pgkit.core.Row(table: "a") pub struct A { pub a: u8 }'
refused 'rename_all is read here as camelCase or snake_case' '@derive(std.Json, Recordset) @std.Json(rename_all: "PascalCase") pub struct A { pub a: i64 }'
refused 'a flattened field has no name' '@derive(std.Json) pub struct B { pub b: i64 } @derive(std.Json, Object) pub struct A { @std.Json(flatten: true) pub a: B }'
refused 'no impl' '@derive(std.Json) pub struct B { pub b: i64 } @derive(std.Json, Recordset) pub struct A { pub a: B }'
refused 'at most 50 fields' "@derive(std.Json, Object) pub struct A { $(for i in $(seq 51); do printf 'pub f%s: i64, ' "$i"; done) }"
echo "refused ok"
