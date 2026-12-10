#!/usr/bin/env bash
# 처음 준비 4단계(사용자 lab, 한 번) 자동화(runbook 0-3·4-5 B, lab-D036 i). lab으로 CloudShell(서울)에서:
#   bash services/app-bird-3/ops/bootstrap-lab.sh [--dry-run] [--rotate-deploy-key]
# 하는 일(있으면 건너뜀·다르면 맞춤):
#   배포 키: SSM에 없으면(또는 --rotate-deploy-key) 새 키를 만들어 개인 키는 SSM에만, 공개 키를 보여 줌(로컬 키는 지움)
#   CI 역할 app-bird-3-ci: 없으면 만들고, 신뢰 정책·인라인 정책 2개(ecr, frontend)를 저장소 JSON으로 맞춤
# 손으로 남는 것(5단계 GitHub): 공개 키를 Deploy keys에 등록(읽기 전용), 시크릿 LAB_CI_ROLE_ARN = 역할 ARN,
#   관리자 비밀번호(manual/README "관리자 비밀번호 정하기"). 끝에 check-manual.sh로 확인.
set -euo pipefail
OPS="$(cd "$(dirname "$0")" && pwd)"; SVC="$OPS/.."
cfg() { python3 "$OPS/config.py" "$@"; }
eval "$(cfg env)"; export AWS_REGION AWS_DEFAULT_REGION
DRY=0; ROT=0
for x in "$@"; do case $x in --dry-run) DRY=1;; --rotate-deploy-key) ROT=1;; *) echo "모르는 옵션: $x" >&2; exit 2;; esac; done
run() { if ((DRY)); then echo "   (dry-run) $1 $2 $3 ${4:-} ${5:-} …" | sed -E "s/[0-9]{12}/<ACCOUNT_ID>/g" >&2; else "$@"; fi; }
die() { echo "중단: $*" >&2; exit 1; }

arn=$(aws sts get-caller-identity --query Arn --output text) || die "AWS 로그인 안 됨"
[[ $arn == *":user/$(cfg p cluster.operator)" ]] || die "사용자 $(cfg p cluster.operator)로 실행해야 함(루트 일은 bootstrap-root.sh)"
ACC=$(aws sts get-caller-identity --query Account --output text)
echo "== 처음 준비 4단계(lab)$( ((DRY)) && echo ', dry-run: 바꾸지 않음') =="

# 1) 배포 키(읽기 전용, ArgoCD가 저장소를 읽음)
K=$(cfg p secrets.deployKey)
if aws ssm get-parameter --name "$K" --query Parameter.Name --output text >/dev/null 2>&1 && ((ROT == 0)); then
  echo "  ✅ 배포 키 SSM $K 있음(바꾸려면 --rotate-deploy-key)"
else
  d=$(mktemp -d); chmod 700 "$d"; trap 'rm -rf "$d"' EXIT
  ssh-keygen -q -t ed25519 -N "" -C argocd-app-bird-3 -f "$d/k"
  run aws ssm put-parameter --name "$K" --type SecureString --value "file://$d/k" --overwrite >/dev/null
  ((DRY)) || aws ssm add-tags-to-resource --resource-type Parameter --resource-id "$K" --tags Key=Service,Value=app-bird-3 >/dev/null
  echo "  ✅ 배포 키 새로 만들어 SSM $K 에 저장(개인 키는 SSM에만, 로컬 키 지움)"
  echo "     → 5단계(손): GitHub claude01 → Settings → Deploy keys → Add deploy key, 제목 argocd-app-bird-3,"
  echo "        Allow write access 체크하지 않음, 아래 한 줄을 붙여넣기(공개 키라 보여도 됨). 예전 키가 있으면 지움:"
  echo "        $(cat "$d/k.pub")"
fi
# 2) CI 역할(GitHub Actions가 OIDC로 들어옴): 신뢰·권한을 저장소 JSON으로 맞춤(계정 ID는 실행할 때만 채움)
R=$NAME-ci; I="$SVC/manual/iam"
fill() { sed "s/<ACCOUNT_ID>/$ACC/g" "$1"; }
aws iam list-open-id-connect-providers --query 'OpenIDConnectProviderList[].Arn' --output text | grep -q token.actions.githubusercontent.com \
  || die "GitHub OIDC 공급자 없음 → 루트로 bootstrap-root.sh 먼저"
if aws iam get-role --role-name "$R" >/dev/null 2>&1; then
  run aws iam update-assume-role-policy --role-name "$R" --policy-document "$(fill "$I/ci-role-trust.json")"
  echo "  ✅ CI 역할 $R 있음(신뢰 정책 맞춤)"
else
  run aws iam create-role --role-name "$R" --assume-role-policy-document "$(fill "$I/ci-role-trust.json")" \
    --tags Key=Service,Value=app-bird-3 Key=Env,Value=lab Key=ManagedBy,Value=bootstrap-lab.sh >/dev/null
  echo "  ✅ CI 역할 $R 만듦"
fi
run aws iam put-role-policy --role-name "$R" --policy-name "$R-ecr" --policy-document "$(fill "$I/ci-role-policy.json")"
run aws iam put-role-policy --role-name "$R" --policy-name "$R-frontend" --policy-document "$(fill "$I/ci-role-frontend-policy.json")"
echo "  ✅ CI 역할 인라인 정책 $R-ecr, $R-frontend 맞춤"
echo "     → 5단계(손): GitHub claude01 → Settings → Secrets and variables → Actions → 시크릿 LAB_CI_ROLE_ARN(없을 때만) 값:"
echo "        arn:aws:iam::<이 계정 ID>:role/$R   (계정 ID는 IAM 콘솔 오른쪽 위. 채팅·문서에는 쓰지 않음)"
# 3) 관리자 비밀번호(aws.admin 앱): 없으면 방법만 안내(비밀번호는 사람이 정함)
for a in $(cfg apps); do
  [[ $(cfg get "$a" admin) == true ]] || continue
  aws ssm get-parameter --name "/$NAME/$a/admin" --query Parameter.Name --output text >/dev/null 2>&1 && { echo "  ✅ 관리자 SSM /$NAME/$a/admin 있음"; continue; }
  echo "  ⚠ 관리자 SSM /$NAME/$a/admin 없음 → services/app-bird-3/manual/README.md '관리자 비밀번호 정하기'(비밀번호는 직접 입력)"
done
echo
((DRY)) || bash "$OPS/check/check-manual.sh" || true
echo "끝. 5단계(GitHub) 손 작업 뒤: bash services/app-bird-3/ops/up.sh --to ready"
