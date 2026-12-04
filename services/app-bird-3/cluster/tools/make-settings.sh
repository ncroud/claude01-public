#!/usr/bin/env bash
# 파드용 lab 설정(base/settings.lab.json)을 만든다: app-bird-2 설정으로 빌드 → lab 값 덮어쓰기.
# 이미지 안 설정은 상용 값이라 파드는 이 파일을 ConfigMap으로 받는다. 비밀값은 없다.
# build 항목(만든 시각 등)은 비교에서 뺀다. app-bird-2 설정이나 lab-overrides.yaml이 바뀌면 다시 돌리고 커밋한다(--check로 최신인지 확인).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; repo="$(cd "$here/../../../.." && pwd)"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
(cd "$repo/services/app-bird-2/backend" && SERVICE_DIR=.. cargo run -q --release -p tools --bin settings -- build "$tmp" lab >/dev/null)
python3 "$repo/services/app-bird-3/build/config/apply_overrides.py" "$repo/services/app-bird-3/build/config/lab-overrides.yaml" "$tmp/settings.json"
python3 - "$tmp/settings.json" <<'PY'
import json, sys
v = json.load(open(sys.argv[1]))["values"]["service"]
assert v["tableName"] == "app-bird-3-data" and "lab." in v["origin"], f"lab 값이 아님: {v}"
PY
out="$here/../apps/calc/base/settings.lab.json"
if [ "${1:-}" = --check ]; then
  same=$(python3 -c 'import json,sys;a,b=(json.load(open(f)) for f in sys.argv[1:]);[x.pop("build",None) for x in (a,b)];print(a==b)' "$tmp/settings.json" "$out")
  [ "$same" = True ] || { echo "base/settings.lab.json이 최신이 아님: make-settings.sh 실행" >&2; exit 1; }
  echo "최신"; exit 0
fi
cp "$tmp/settings.json" "$out"; echo "생성: $out"
