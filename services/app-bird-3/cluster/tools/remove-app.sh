#!/usr/bin/env bash
# 앱 하나 삭제(lab-D024). 정해진 순서로 진행하고, 단계마다 확인한다. AWS 삭제는 직접 하지 않고 할 일을 보여 준다.
#   사용: bash remove-app.sh <앱> plan     지울 것과 순서만 보여 줌(기본)
#         bash remove-app.sh <앱> git      Git에서 앱 폴더 삭제(로컬 작업 트리, 커밋·push는 사람이)
#         bash remove-app.sh <앱> verify   (main 병합 뒤, 클러스터 접속 상태) ArgoCD가 다 지웠는지 확인
#   순서: plan → git → 커밋·push·검사·main 병합(허락) → verify → AWS 정리(서비스만 내림 / 완전 삭제)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; cl="$(cd "$here/.." && pwd)"
app=${1:?사용: bash remove-app.sh <앱> [plan|git|verify]}; step=${2:-plan}
d="$cl/apps/$app"
ns_of() { sed -n 's/^namespace: *\([^ #]*\).*/\1/p' "$d/app.yaml"; }
case "$step" in
plan)
  [ -f "$d/app.yaml" ] || { echo "앱 $app 없음(이미 Git에서 지웠으면 verify)" >&2; exit 1; }
  ns=$(ns_of); hosts=$(grep -rhs "host:" "$d/ingress" | awk '{print $NF}' | sort -u | tr '\n' ' ')
  cat <<T
앱 $app 삭제 계획
  Git:      services/app-bird-3/cluster/apps/$app/ (네임스페이스 $ns${hosts:+, host $hosts})
  클러스터: ArgoCD가 Application $app과 자원(파드·Service·Ingress·네임스페이스) 삭제 → ALB 규칙·DNS 레코드는 컨트롤러가 정리
  AWS(서비스만 내림): Pod Identity 연결 $ns/$app, 역할 app-bird-3-$app${hosts:+, 원본 인증서·CloudFront(있으면)}
  AWS(완전 삭제):     위 + ECR app-bird-3/$app(이미지 비우고), 앱 데이터(테이블 등)
다음: bash remove-app.sh $app git
T
  ;;
git)
  [ -f "$d/app.yaml" ] || { echo "앱 $app 없음" >&2; exit 1; }
  ns=$(ns_of)
  if [ -n "$(git -C "$cl" ls-files "$d")" ]; then git -C "$cl" rm -rq "$d"; fi
  rm -rf "$d"   # 커밋 전 파일까지
  case "$ns" in lab-*) ;; *) echo "참고: 네임스페이스 $ns는 AppProject apps 허용 목록에 남아 있음. 다른 앱이 안 쓰면 projects.yaml에서 지운다.";; esac
  echo "Git에서 삭제함(커밋 전). 다음: 커밋·push → 매니페스트 검사 → main 병합(허락) → bash remove-app.sh $app verify"
  ;;
verify)
  ctx=$(kubectl config current-context); case "$ctx" in *app-bird-3*) ;; *) echo "중단: 현재 클러스터가 app-bird-3이 아님($ctx)" >&2; exit 1;; esac
  ok=1
  kubectl -n argocd get application "$app" >/dev/null 2>&1 && { echo "✗ Application $app 남음(ArgoCD가 아직 처리 중일 수 있음, 2~3분 뒤 다시)"; ok=0; } || echo "✓ Application $app 없음"
  left=$(kubectl get ingress -A -o jsonpath='{range .items[*]}{.metadata.namespace}/{.metadata.name}{" "}{.metadata.annotations.alb\.ingress\.kubernetes\.io/tags}{"\n"}{end}' | grep "App=$app" || true)
  [ -z "$left" ] && echo "✓ 앱 $app Ingress 없음" || { echo "✗ Ingress 남음: $left"; ok=0; }
  albs=$(aws elbv2 describe-load-balancers --region ap-northeast-2 --query 'LoadBalancers[?starts_with(LoadBalancerName, `k8s-appbird3`)].LoadBalancerName' --output text)
  echo "  공유 ALB: ${albs:-없음} (다른 앱이 있으면 남는 게 정상, 앱이 하나도 없으면 없어야 함)"
  [ $ok = 1 ] && cat <<T
클러스터 정리 끝. AWS 정리(사용자):
  서비스만 내림: EKS → 액세스 → Pod Identity 연결($app) 삭제, IAM 역할 app-bird-3-$app 삭제, (있으면) 원본 인증서·CloudFront·external-dns 범위
  완전 삭제:     + ECR app-bird-3/$app 이미지 비우고 삭제, 앱 데이터
T
  ;;
*) echo "단계는 plan | git | verify" >&2; exit 1;;
esac
