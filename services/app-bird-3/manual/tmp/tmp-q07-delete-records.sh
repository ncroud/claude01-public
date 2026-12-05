#!/usr/bin/env bash
# lab-Q07 A안(한 번만): 손으로 만든 화면 도메인 A·AAAA 레코드를 지운다(가져오기 미지원 → app 스택이 새로 만든다). 끝나면 지운다(tmp-).
#   bash tmp-q07-delete-records.sh <앱>           # 미리보기
#   bash tmp-q07-delete-records.sh <앱> --apply   # 삭제(바로 다음에 up.sh --only app을 실행해야 한다: 그 사이 도메인이 안 열림)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; cfg() { python3 "$here/../../ops/config.py" "$@"; }
app=${1:?사용: bash tmp-q07-delete-records.sh <앱> [--apply]}
d=$(cfg get "$app" web.domain); z=$(cfg get "$app" web.hostedZoneId)
[[ -n $d && -n $z ]] || { echo "중단: $app 화면 도메인 없음" >&2; exit 1; }
aws cloudformation describe-stacks --stack-name app-bird-3-app-$app >/dev/null 2>&1 || { echo "중단: app 스택이 아직 없음(tmp-q07-import.py app 먼저)" >&2; exit 1; }
recs=$(aws route53 list-resource-record-sets --hosted-zone-id "$z" --query "ResourceRecordSets[?Name=='$d.' && (Type=='A' || Type=='AAAA')]" --output json)
echo "== $d 레코드 =="; echo "$recs" | python3 -c 'import json,sys;[print("  ",r["Type"],(r.get("AliasTarget") or {}).get("DNSName","")) for r in json.load(sys.stdin)]'
[[ ${2:-} == --apply ]] || { echo "미리보기만. 삭제: 끝에 --apply"; exit 0; }
[[ $recs != "[]" ]] || { echo "이미 없음"; exit 0; }
batch=$(echo "$recs" | python3 -c 'import json,sys;print(json.dumps({"Changes":[{"Action":"DELETE","ResourceRecordSet":r} for r in json.load(sys.stdin)]}))')
aws route53 change-resource-record-sets --hosted-zone-id "$z" --change-batch "$batch" >/dev/null
echo "✅ 삭제. 지금 바로: APP=$app bash services/app-bird-3/ops/up.sh --only app"
