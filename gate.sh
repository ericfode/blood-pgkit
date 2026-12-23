#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
export PATH="$HOME/.blood/bin:$PATH"

if git grep --untracked -nE '(^|[^:"])//' -- '*.blood'; then
  echo "gate: comments are forbidden" >&2
  exit 1
fi

if ! docker info >/dev/null 2>&1; then
  echo "gate: the tests start PostgreSQL 19 in Docker, and Docker is not running" >&2
  exit 1
fi

sweep() { docker ps -aq --filter label=pgkit.scratch | xargs -r docker rm -fv >/dev/null; }
trap sweep EXIT

blood run pgkit.generate.main -- --check pkg/live/sample.sql pkg/live/sample_tests.blood pgkit.live.sample
./refused.sh
blood test
blood check
blood lint >/dev/null
echo "gate ok ($(blood --version))"
