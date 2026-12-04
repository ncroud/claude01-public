#!/usr/bin/env bash
# lab CloudFront에 /api 동작 3개를 넣는다. 기본은 미리보기만 하고, --apply를 줄 때만 바꾼다.
# 같은 경로 동작이 이미 있으면 새 설정으로 바꾼다(여러 번 실행해도 결과가 같다).
# 사용: bash tmp-add-api-behaviors.sh            # 미리보기
#       bash tmp-add-api-behaviors.sh --apply    # 실제 반영
set -euo pipefail
PROD=<CF_DISTRIBUTION_ID>
DOMAIN=lab.nc2030.com
# 배포 ID는 옮겨 적지 않고 도메인으로 찾는다(O와 0 혼동 방지).
DIST=${DIST:-$(aws cloudfront list-distributions --output text \
  --query "DistributionList.Items[?Aliases.Items[0]=='$DOMAIN'].Id")}
[[ $DIST =~ ^E[A-Z0-9]+$ ]] || { echo "중단: $DOMAIN 배포를 하나로 찾지 못함 ($DIST)" >&2; exit 1; }
ORIGIN=origin-lab.nc2030.com
CACHING_DISABLED=4135ea2d-6df8-44a3-9df3-4b5a84be39ad   # AWS 관리형
SECURITY_HEADERS=67f7725c-6f97-4210-82d7-5512b31e9d03   # AWS 관리형
[ "$DIST" != "$PROD" ] || { echo "중단: 상용 배포 ID입니다" >&2; exit 1; }

id_of() { # $1=cache|origin-request  $2=Cache|OriginRequest  $3=이름
  aws cloudfront "list-$1-policies" --type custom --output text \
    --query "${2}PolicyList.Items[?${2}Policy.${2}PolicyConfig.Name=='$3'].${2}Policy.Id"
}
API_CACHE=$(id_of cache Cache app-bird-3-api)
ORP=$(id_of origin-request OriginRequest app-bird-3-origin)
for v in API_CACHE ORP; do [[ ${!v} =~ ^[0-9a-f-]{36}$ ]] || { echo "중단: 정책을 못 찾음 ($v=${!v})" >&2; exit 1; }; done

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
aws cloudfront get-distribution-config --id "$DIST" > "$TMP/cur.json"

python3 - "$TMP" "$DOMAIN" "$ORIGIN" "$CACHING_DISABLED" "$API_CACHE" "$ORP" "$SECURITY_HEADERS" <<'PY'
import json, sys
tmp, domain, origin, disabled, api_cache, orp, sec = sys.argv[1:]
cur = json.load(open(f"{tmp}/cur.json"))
cfg = cur["DistributionConfig"]
if domain not in cfg.get("Aliases", {}).get("Items", []):
    sys.exit(f"중단: 대체 도메인에 {domain}이 없습니다")
ids = [o["Id"] for o in cfg["Origins"]["Items"] if o["DomainName"] == origin]
if not ids:
    sys.exit(f"중단: 원본 {origin}이 없습니다")
m = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
def b(path, cache):
    return {"PathPattern": path, "TargetOriginId": ids[0], "ViewerProtocolPolicy": "redirect-to-https",
            "Compress": True,
            "AllowedMethods": {"Quantity": 7, "Items": m, "CachedMethods": {"Quantity": 2, "Items": ["GET", "HEAD"]}},
            "CachePolicyId": cache, "OriginRequestPolicyId": orp, "ResponseHeadersPolicyId": sec,
            "FunctionAssociations": {"Quantity": 0}, "LambdaFunctionAssociations": {"Quantity": 0},
            "SmoothStreaming": False, "FieldLevelEncryptionId": "",
            "TrustedSigners": {"Enabled": False, "Quantity": 0}, "TrustedKeyGroups": {"Enabled": False, "Quantity": 0}}
new = [b("/api/admin/*", disabled), b("/api/jobs/*", disabled), b("/api/*", api_cache)]
paths = {x["PathPattern"] for x in new}
old = [x for x in cfg.get("CacheBehaviors", {}).get("Items", []) if x["PathPattern"] not in paths]
items = new + old
cfg["CacheBehaviors"] = {"Quantity": len(items), "Items": items}
json.dump(cfg, open(f"{tmp}/new.json", "w"))
open(f"{tmp}/etag", "w").write(cur["ETag"])
print("반영할 동작 순서:")
for x in items:
    print(f"  {x['PathPattern']:<14} → {x['TargetOriginId']}  캐시 {x['CachePolicyId']}")
print(f"  기본값(*)      → {cfg['DefaultCacheBehavior']['TargetOriginId']}  (변경 없음)")
PY

if [ "${1:-}" != "--apply" ]; then echo "미리보기만 했습니다. 반영하려면 --apply"; exit 0; fi
aws cloudfront update-distribution --id "$DIST" --if-match "$(cat "$TMP/etag")" \
  --distribution-config "file://$TMP/new.json" --query 'Distribution.Status' --output text
echo "반영 요청 완료. 상태가 Deployed가 될 때까지 몇 분 걸립니다."
