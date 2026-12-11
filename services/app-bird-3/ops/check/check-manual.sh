#!/usr/bin/env bash
# 손으로 할 것(ops/manual.yaml)이 되어 있나 확인(조회만, 비용 0, 값은 출력하지 않음).
# 클러스터 기동에 꼭 필요한 것(needed: true)이 빠지면 ❌·종료 코드 1, 꼭 필요하지 않은 것은 ⚠ 알림만(종료 코드 0).
#   bash check-manual.sh          전부(start·true가 빠지면 종료 코드 1, false는 알림)
#   bash check-manual.sh start    완전 기본(needed: start)만 — up.sh가 맨 처음에 부르고 빠지면 바로 멈춤
# 단계(stage) 순서로 확인: 1 AWS 밖 준비 → 2 루트 → 3 AWS 밖 연결 → 4 lab 손 → 5 GitHub 등록.
# start 항목이 빠진 첫 단계에서 멈추고 뒤 단계는 확인하지 않는다(앞이 없으면 뒤는 어차피 안 됨, 사용자 2026-12-10).
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cfg() { python3 "$here/../config.py" "$@"; }
_env=$(cfg env) && APPS=$(cfg apps) || { echo "값 파일 오류(python3 ops/config.py check)" >&2; exit 2; }
eval "$_env"; unset _env; R=$AWS_REGION

only=${1:-all}
# 공개 DNS(DNS over HTTPS, dig 없이)로 묻기. 연결 안 되면 빈 출력
doh() { curl -fsS --max-time 8 "https://dns.google/resolve?name=$1&type=$2" 2>/dev/null; }
# 도메인이 등록되어 있나: SOA 권한 영역 이름이 최상위(com 등)보다 아래면 등록됨. 연결 안 되면 2
domain_registered() {
  local a d j; for a in $APPS; do d=$(cfg get "$a" web.domain); [[ -z $d ]] && continue
    j=$(doh "$d" SOA); [[ -z $j ]] && return 2
    python3 -c 'import sys,json
j=json.load(sys.stdin); r=[x["name"] for x in j.get("Answer",[])+j.get("Authority",[]) if x.get("type")==6]
sys.exit(0 if r and r[0].strip(".").count(".")>=1 else 1)' <<<"$j" || return 1
  done; }
# 등록 업체 네임서버가 Route 53 영역 네임서버와 같은가(위임). 연결 안 되면 2
ns_delegated() {
  local z n want got; for z in $(for a in $APPS; do cfg get "$a" web.hostedZoneId; done | sort -u); do
    n=$(aws route53 get-hosted-zone --id "$z" --query HostedZone.Name --output text 2>/dev/null) || return 1
    want=$(aws route53 get-hosted-zone --id "$z" --query 'DelegationSet.NameServers' --output text 2>/dev/null | tr '\t' '\n' | tr A-Z a-z | sed 's/\.$//' | sort)
    got=$(doh "$n" NS); [[ -z $got ]] && return 2
    got=$(python3 -c 'import sys,json
for x in json.load(sys.stdin).get("Answer",[]):
  if x.get("type")==2: print(x["data"].lower().rstrip("."))' <<<"$got" | sort)
    [[ -n $want && $want == "$got" ]] || return 1
  done; }
# SOA 부정 캐시가 60초 이하인가(lab-Q38: 길면 켠 직후 CloudFront 502 OriginDnsError)
soa_negttl() {
  local z t v; for z in $(for a in $APPS; do cfg get "$a" web.hostedZoneId; done | sort -u); do
    read -r t v < <(aws route53 list-resource-record-sets --hosted-zone-id "$z" --query "ResourceRecordSets[?Type=='SOA']|[0].[TTL,ResourceRecords[0].Value]" --output text 2>/dev/null) || return 1
    v=${v##* }; [[ -n $t && $t -le 60 || -n $v && $v -le 60 ]] || return 1
  done; }
caller_lab()    { [[ $(aws sts get-caller-identity --query Arn --output text 2>/dev/null) == *":user/$(cfg p cluster.operator)" ]]; }
lab_user()      { aws iam get-user --user-name "$(cfg p cluster.operator)" >/dev/null 2>&1; }
hosted_zones()  { local a z; for a in $APPS; do z=$(cfg get "$a" web.hostedZoneId); [[ -z $z ]] && continue; aws route53 get-hosted-zone --id "$z" >/dev/null 2>&1 || return 1; done; }
deploy_key_ssm(){ aws ssm get-parameter --region $R --name "$(cfg p secrets.deployKey)" --query Parameter.Name --output text >/dev/null 2>&1; }
# 저장소를 실제로 읽어 본다(키 값은 임시 파일에만, 끝나면 지움). 연결 자체가 안 되면 2(확인 불가, 멈추지 않음)
deploy_key_github() {
  local k r; k=$(mktemp); chmod 600 "$k"
  aws ssm get-parameter --region $R --name "$(cfg p secrets.deployKey)" --with-decryption --query Parameter.Value --output text >"$k" 2>/dev/null || { rm -f "$k"; return 1; }
  r=$(GIT_SSH_COMMAND="ssh -i $k -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 -o BatchMode=yes" \
      timeout 20 git ls-remote git@github.com:ncroud/claude01.git HEAD 2>&1); local s=$?
  rm -f "$k"
  ((s == 0)) && return 0
  [[ $r == *"Permission denied"* || $r == *"not found"* ]] && return 1
  return 2
}
oidc_provider() { aws iam list-open-id-connect-providers --query 'OpenIDConnectProviderList[].Arn' --output text 2>/dev/null | grep -q token.actions.githubusercontent.com; }
ci_role()       { aws iam get-role --role-name "$NAME-ci" >/dev/null 2>&1; }
budget()        { aws budgets describe-budget --account-id "$(aws sts get-caller-identity --query Account --output text)" --budget-name "$NAME" >/dev/null 2>&1; }
admin_ssm()     { local a; for a in $APPS; do [[ $(cfg get "$a" admin) == true ]] || continue; aws ssm get-parameter --region $R --name "/$NAME/$a/admin" --query Parameter.Name --output text >/dev/null 2>&1 || return 1; done; }

SN=([1]="AWS 밖 준비" [2]="루트로 할 것" [3]="AWS 밖 연결" [4]="lab 손 작업" [5]="GitHub 등록")
fails=0; sfails=0; cur=""; stop=""
[[ $only == start ]] && echo "== 완전 기본(손으로 먼저, 없으면 멈춤) ==" || echo "== 손으로 할 것(ops/manual.yaml) =="
while IFS='|' read -r name kind where fn need st; do
  [[ $only == start && $need != start ]] && continue
  if [[ $st != "$cur" ]]; then
    [[ -n $cur ]] && ((sfails > 0)) && { stop=$cur; break; }
    cur=$st; echo "-- ${st}단계: ${SN[$st]} --"
  fi
  if [[ -z $fn ]]; then printf '  ⚪ %-6s %s: 확인 불가, 직접 확인하세요(%s)\n' "$kind" "$name" "$where"; continue; fi
  "$fn"; s=$?
  case $s in
    0) printf '  ✅ %-6s %s\n' "$kind" "$name";;
    2) printf '  ⚠ %-6s %s: 확인 불가(연결 안 됨, %s)\n' "$kind" "$name" "$where";;
    *) if [[ $need == start || $need == true ]]; then printf '  ❌ %-6s %s → %s (%s)\n' "$kind" "$name" "$where" "$([[ $need == start ]] && echo '완전 기본: 시작 전에 필요' || echo '클러스터에 꼭 필요')"; fails=$((fails+1)); [[ $need == start ]] && sfails=$((sfails+1))
       else printf '  ⚠ %-6s %s → %s (알림만, 클러스터 기동과 상관없어 진행)\n' "$kind" "$name" "$where"; fi;;
  esac
done < <(python3 -c 'import sys,yaml
for i in sorted(yaml.safe_load(open(sys.argv[1])), key=lambda i: int(i["stage"])): print("|".join([i["name"], i["kind"], i["where"], i.get("check") or "", str(i.get("needed")).lower(), str(i["stage"])]))' "$here/../manual.yaml")
[[ -n $stop ]] && echo "  (${stop}단계에서 멈춤: 이 단계를 먼저 끝내야 다음 단계를 확인합니다)"
if [[ $only == start ]]; then ((fails == 0)) && echo "결과: 완전 기본 됨" || { echo "결과: 완전 기본 ${fails}개 안 됨 → ${cur}단계(${SN[$cur]})부터 손으로(runbook 0장)"; exit 1; }
else ((fails == 0)) && echo "결과: 클러스터에 꼭 필요한 손 항목 모두 됨(⚠는 알림)" || { echo "결과: 꼭 필요한 손 항목 ${fails}개 안 됨 → ${cur}단계(${SN[$cur]})부터"; exit 1; }; fi
