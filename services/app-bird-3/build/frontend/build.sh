#!/usr/bin/env bash
# lab 화면 빌드: app-bird-2 화면을 lab 설정으로 빌드하고 검색엔진 색인을 막는다.
# (docs/services/app-bird-3/infra/infrastructure.md 4장 "설정")
#   사용: services/app-bird-3/build/frontend/build.sh      → 결과 services/app-bird-2/frontend/dist
#   먼저 화면 폴더에서 npm ci. app-bird-2 코드·설정은 바꾸지 않는다.
# app-bird-2의 npm run build는 처음에 설정을 다시 만들므로(prepare.mjs) 그대로 쓰면 덮어쓴 값이 사라진다.
# 그래서 준비 → lab 값 덮어쓰기 → package.json build의 나머지 단계 순서로 돌린다.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../../../.." && pwd)"
app="${APP_DIR:-services/app-bird-2}"
fe="$repo/$app/frontend"
cd "$fe"

node scripts/prepare.mjs
python3 "$here/../config/apply_overrides.py" "$here/../config/lab-overrides.yaml" .gen/settings.json .gen/config.json
cp .gen/config.json public/config.json

prefix='node scripts/prepare.mjs && '
rest="$(node -e '
  const s = require("./package.json").scripts.build, p = process.argv[1];
  if (!s.startsWith(p)) { console.error("app-bird-2 build 스크립트 형식이 바뀜(services/app-bird-3/build/frontend/build.sh 확인): " + s); process.exit(1); }
  console.log(s.slice(p.length));' "$prefix")"
PATH="$fe/node_modules/.bin:$PATH" bash -c "$rest"

# 검색엔진 색인 차단: robots.txt 전부 막기, sitemap 제거, 상용 사이트 소유 확인 파일(google*.html, naver*.html) 제거, 모든 화면에 noindex
printf 'User-agent: *\nDisallow: /\n' > dist/robots.txt
rm -f dist/sitemap.xml
find dist -maxdepth 1 \( -name 'google*.html' -o -name 'naver*.html' \) -print -delete | sed 's/^/상용 소유 확인 파일 제거: /'
mapfile -t pages < <(find dist -name '*.html')
for f in "${pages[@]}"; do
  grep -q '<head>' "$f" || { echo "<head> 없음: $f"; exit 1; }
  sed -i 's#<head>#<head><meta name="robots" content="noindex, nofollow">#' "$f"
done

# 확인: 상용 주소가 남지 않았는지, 모든 화면에 noindex가 있는지
origin="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["values"]["service"]["origin"])' .gen/settings.json)"
# 주소 형태(https://calc…, //calc…)만 본다. 로고 글자·저작권 줄의 'calc.nc2030.com'은 app-bird-2 코드에 고정된 글자라 남는다.
if grep -rlE '(https?:)?//calc\.nc2030\.com' dist >/dev/null; then echo "상용 주소가 남음:"; grep -rlE '(https?:)?//calc\.nc2030\.com' dist; exit 1; fi
missing="$(grep -L 'name="robots" content="noindex' "${pages[@]}" || true)"
[ -z "$missing" ] || { echo "noindex 빠짐: $missing"; exit 1; }
echo "lab 화면 빌드 완료: 주소 $origin, 화면 ${#pages[@]}개 noindex, robots.txt 전부 차단"
