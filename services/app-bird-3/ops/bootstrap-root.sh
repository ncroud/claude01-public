#!/usr/bin/env bash
# 처음 준비 2단계(루트, 한 번) 자동화(runbook 0-1·0-2, lab-D036 i). 루트로 CloudShell(서울)에서:
#   bash services/app-bird-3/ops/bootstrap-root.sh [--dry-run]
#   BUDGET_EMAIL=<알림 받을 주소> 를 주면 예산 알림 주소로 씀(없으면 물어봄, 저장소·화면에 남기지 않음)
# 하는 일(있으면 건너뜀·다르면 맞춤, 몇 번 돌려도 같음):
#   lab-operators-policy(저장소 JSON과 다르면 새 버전) → 그룹 lab-operators → 사용자 lab(그룹에 넣음)
#   → GitHub OIDC 공급자 → Route 53 영역(settings의 영역 ID가 없을 때만 새로 만들고 ID·네임서버 안내)
#   → 비용 할당 태그 Service 켜기 → 예산 app-bird-3(월 $15, 태그 Service=app-bird-3, 50·80·100%·예측 100%)
# 손으로 남는 것: 루트 로그인·루트 MFA, lab 콘솔 비밀번호·MFA, 등록 업체 네임서버(3단계), 계정 전체 예산·이상 탐지(선택)
# 루트 CloudShell에는 저장소가 없을 수 있음: 공개 저장소(claude01-public)를 받아 실행해도 같다.
set -euo pipefail
OPS="$(cd "$(dirname "$0")" && pwd)"; SVC="$OPS/.."
cfg() { python3 "$OPS/config.py" "$@"; }
eval "$(cfg env)"; export AWS_REGION AWS_DEFAULT_REGION
DRY=0; [[ ${1:-} == --dry-run ]] && DRY=1
run() { if ((DRY)); then echo "   (dry-run) $1 $2 $3 ${4:-} ${5:-} …" | sed -E "s/[0-9]{12}/<ACCOUNT_ID>/g" >&2; else "$@"; fi; }
die() { echo "중단: $*" >&2; exit 1; }
POL=lab-operators-policy; GRP=lab-operators; USR=$(cfg p cluster.operator)
OIDC=token.actions.githubusercontent.com

arn=$(aws sts get-caller-identity --query Arn --output text) || die "AWS 로그인 안 됨"
[[ $arn == *":root" ]] || die "루트로 실행해야 함(지금: ${arn##*/}). lab 일은 bootstrap-lab.sh"
ACC=$(aws sts get-caller-identity --query Account --output text)
echo "== 처음 준비 2단계(루트)$( ((DRY)) && echo ', dry-run: 바꾸지 않음') =="

# 1) 정책: 없으면 만들고, 있으면 기본 버전과 비교해 다르면 새 버전(5개 한도면 가장 오래된 비기본 버전 지움)
P=arn:aws:iam::$ACC:policy/$POL; DOC="$SVC/manual/iam/lab-operators-policy.json"
if ! aws iam get-policy --policy-arn "$P" >/dev/null 2>&1; then
  run aws iam create-policy --policy-name $POL --policy-document "file://$DOC" >/dev/null; echo "  ✅ 정책 $POL 만듦"
else
  v=$(aws iam get-policy --policy-arn "$P" --query Policy.DefaultVersionId --output text)
  cur=$(aws iam get-policy-version --policy-arn "$P" --version-id "$v" --query PolicyVersion.Document --output json)
  if python3 -c 'import json,sys,urllib.parse as u
a=json.loads(sys.argv[1]); a=json.loads(u.unquote(a)) if isinstance(a,str) else a
sys.exit(0 if a==json.load(open(sys.argv[2])) else 1)' "$cur" "$DOC"; then echo "  ✅ 정책 $POL 같음"
  else
    n=$(aws iam list-policy-versions --policy-arn "$P" --query 'length(Versions)' --output text)
    if ((n >= 5)); then o=$(aws iam list-policy-versions --policy-arn "$P" --query 'Versions[?!IsDefaultVersion]|sort_by(@,&CreateDate)[0].VersionId' --output text)
      run aws iam delete-policy-version --policy-arn "$P" --version-id "$o"; fi
    run aws iam create-policy-version --policy-arn "$P" --policy-document "file://$DOC" --set-as-default >/dev/null
    echo "  ✅ 정책 $POL 저장소 JSON으로 새 버전(기본)"
  fi
fi
# 2) 그룹 + 정책 연결
aws iam get-group --group-name $GRP >/dev/null 2>&1 || { run aws iam create-group --group-name $GRP >/dev/null; echo "  ✅ 그룹 $GRP 만듦"; }
aws iam list-attached-group-policies --group-name $GRP --query 'AttachedPolicies[].PolicyName' --output text 2>/dev/null | grep -qw $POL \
  || { run aws iam attach-group-policy --group-name $GRP --policy-arn "$P"; echo "  ✅ 그룹에 정책 연결"; }
echo "  ✅ 그룹 $GRP + $POL"
# 3) 사용자 + 그룹
if ! aws iam get-user --user-name "$USR" >/dev/null 2>&1; then
  run aws iam create-user --user-name "$USR" --tags Key=Service,Value=app-bird-3 >/dev/null; echo "  ✅ 사용자 $USR 만듦"
  echo "     → 손: IAM → 사용자 $USR → 보안 자격 증명 → 콘솔 비밀번호 만들기 + MFA 등록(값은 채팅·문서에 쓰지 않음)"
fi
aws iam list-groups-for-user --user-name "$USR" --query 'Groups[].GroupName' --output text 2>/dev/null | grep -qw $GRP \
  || run aws iam add-user-to-group --user-name "$USR" --group-name $GRP
echo "  ✅ 사용자 $USR ∈ $GRP"
# 4) GitHub OIDC 공급자(지문은 AWS가 더 이상 확인하지 않지만 CLI 형식상 넣음)
if aws iam list-open-id-connect-providers --query 'OpenIDConnectProviderList[].Arn' --output text | grep -q $OIDC; then echo "  ✅ GitHub OIDC 공급자 있음"
else run aws iam create-open-id-connect-provider --url https://$OIDC --client-id-list sts.amazonaws.com \
       --thumbprint-list 6938fd4d98bab03faadb97b34396831e3780aea1 --tags Key=Service,Value=app-bird-3 >/dev/null; echo "  ✅ GitHub OIDC 공급자 만듦"; fi
# 5) Route 53 영역: 설정의 영역 ID가 있으면 그대로. 없으면 도메인의 상위 영역을 새로 만들고 ID·네임서버를 알려 줌(설정에 적는 것은 사람)
for a in $(cfg apps); do
  z=$(cfg get "$a" web.hostedZoneId); d=$(cfg get "$a" web.domain); [[ -n $z && -n $d ]] || continue
  if aws route53 get-hosted-zone --id "$z" >/dev/null 2>&1; then echo "  ✅ Route 53 영역 $z($a)"; continue; fi
  apex=$(awk -F. '{print $(NF-1)"."$NF}' <<<"$d")
  ex=$(aws route53 list-hosted-zones-by-name --dns-name "$apex." --query "HostedZones[?Name=='$apex.'].Id" --output text | sed 's|/hostedzone/||')
  if [[ -n $ex ]]; then echo "  ⚠ 설정의 영역 $z 없음, 같은 이름 영역 $ex 있음 → settings.yaml appDefaults.web.hostedZoneId(또는 앱 app.yaml)를 $ex 로 고침"; continue; fi
  run aws route53 create-hosted-zone --name "$apex" --caller-reference "app-bird-3-$(date +%s)" >/dev/null
  ex=$(aws route53 list-hosted-zones-by-name --dns-name "$apex." --query "HostedZones[?Name=='$apex.'].Id" --output text 2>/dev/null | sed 's|/hostedzone/||')
  echo "  ✅ Route 53 영역 $apex 만듦(ID ${ex:-dry-run}) → settings.yaml hostedZoneId를 이 값으로 고치고 Claude에게 알림"
  [[ -n $ex ]] && { echo "     → 3단계(손): 등록 업체 네임서버를 아래 4개로:"; aws route53 get-hosted-zone --id "$ex" --query DelegationSet.NameServers --output text | tr '\t' '\n' | sed 's/^/        /'; }
done
# 5-1) SOA 부정 캐시 60초(lab-Q38): 클러스터를 켤 때마다 origin 레코드가 새로 생기는데, 그 전에 받은 "없음" 답을
#      CloudFront가 SOA TTL(기본 900초)만큼 기억해 502(OriginDnsError)를 냄 → SOA TTL·최솟값을 60으로
for z in $(for a in $(cfg apps); do cfg get "$a" web.hostedZoneId; done | sort -u); do
  aws route53 get-hosted-zone --id "$z" >/dev/null 2>&1 || continue
  read -r n t v < <(aws route53 list-resource-record-sets --hosted-zone-id "$z" --query "ResourceRecordSets[?Type=='SOA']|[0].[Name,TTL,ResourceRecords[0].Value]" --output text)
  read -r -a f <<<"$v"
  if [[ $t == 60 && ${f[6]} == 60 ]]; then echo "  ✅ SOA 부정 캐시 60초($z)"; continue; fi
  f[6]=60; nv="${f[*]}"
  run aws route53 change-resource-record-sets --hosted-zone-id "$z" --change-batch \
    "{\"Changes\":[{\"Action\":\"UPSERT\",\"ResourceRecordSet\":{\"Name\":\"$n\",\"Type\":\"SOA\",\"TTL\":60,\"ResourceRecords\":[{\"Value\":\"$nv\"}]}}]}" >/dev/null
  echo "  ✅ SOA 부정 캐시 ${t}초 → 60초($z)"
done
# 6) 비용 할당 태그 Service(태그 붙은 비용이 한 번 집계돼야 켤 수 있음 → 처음엔 실패할 수 있어 알림만)
if run aws ce update-cost-allocation-tags-status --cost-allocation-tags-status TagKey=Service,Status=Active >/dev/null 2>&1; then echo "  ✅ 비용 할당 태그 Service 켬"
else echo "  ⚠ 비용 할당 태그 Service: 아직 못 켬(태그 비용이 처음 집계된 다음 날 다시 실행)"; fi
# 7) 예산 app-bird-3
if aws budgets describe-budget --account-id "$ACC" --budget-name app-bird-3 >/dev/null 2>&1; then echo "  ✅ 예산 app-bird-3 있음"
else
  mail=${BUDGET_EMAIL:-}; [[ -n $mail ]] || { ((DRY)) && mail=dry@example.invalid || read -r -p "   예산 알림 받을 이메일: " mail </dev/tty; }
  [[ $mail == *@* ]] || die "이메일 형식이 아님"
  B='{"BudgetName":"app-bird-3","BudgetLimit":{"Amount":"15","Unit":"USD"},"TimeUnit":"MONTHLY","BudgetType":"COST","CostFilters":{"TagKeyValue":["user:Service$app-bird-3"]}}'
  N=$(python3 -c 'import json,sys
m=sys.argv[1]; s=[{"SubscriptionType":"EMAIL","Address":m}]
n=[("ACTUAL",50),("ACTUAL",80),("ACTUAL",100),("FORECASTED",100)]
print(json.dumps([{"Notification":{"NotificationType":t,"ComparisonOperator":"GREATER_THAN","Threshold":v,"ThresholdType":"PERCENTAGE"},"Subscribers":s} for t,v in n]))' "$mail")
  run aws budgets create-budget --account-id "$ACC" --budget "$B" --notifications-with-subscribers "$N"
  echo "  ✅ 예산 app-bird-3 만듦(월 \$15, 알림 4개)"
fi
echo
echo "끝. 다음: 3단계(등록 업체 네임서버, 새 영역이면) → lab으로 로그인해 bash services/app-bird-3/ops/bootstrap-lab.sh"
echo "손으로 남은 것: 루트 MFA, $USR 콘솔 비밀번호·MFA, (선택) 계정 전체 예산·비용 이상 탐지(runbook 0-2)"
