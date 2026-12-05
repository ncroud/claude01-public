#!/usr/bin/env bash
# app-bird-3 끄기(lab-D029, runbook 4-4 F 2026-12-04 실측 순서). 비용 나는 cluster 스택만 지우고 나머지는 남긴다.
# CloudShell에서 저장소 맨 위로부터: bash services/app-bird-3/ops/down.sh [옵션]   옵션은 up.sh와 같다(--list·--pause·--only·--skip·--from·--to·--dry-run)
# 순서가 중요하다: 앱(Ingress)을 먼저 지워야 LB Controller가 ALB를 정리한다. ALB가 남으면 멈춘다.
source "$(dirname "$0")/steps.sh"
parse_opts "$@"

step_apps() {
  cluster_exists || { echo "   클러스터 없음"; return; }
  aws eks update-kubeconfig --name $NAME >/dev/null
  kubectl -n argocd delete applicationset apps --ignore-not-found --timeout=180s
}
step_alb() {
  local i n
  for i in $(seq 1 30); do n=$(alb_count); echo "   ALB ${n}개"; [[ $n == 0 ]] && return; sleep 10; done
  die "ALB가 5분 넘게 남음 → 스택을 지우지 않고 멈춤(LBC 로그: kubectl -n kube-system logs deploy/aws-load-balancer-controller)"
}
step_dns() {   # 화면 있는 앱의 원본 레코드(external-dns가 지움). 남아도 비용은 없다
  local a o z i r
  for a in $(python3 "$OPS/app-config.py" apps); do
    o=$(python3 "$OPS/app-config.py" get "$a" web.originDomain); [[ -n $o ]] || continue
    z=$(python3 "$OPS/app-config.py" get "$a" web.hostedZoneId)
    for i in $(seq 1 12); do
      r=$(aws route53 list-resource-record-sets --hosted-zone-id "$z" --query "ResourceRecordSets[?Name=='$o.'&&Type=='A'].Type" --output text)
      [[ -z $r ]] && break; sleep 10
    done
    [[ -z $r ]] && echo "   ✅ [$a] $o 레코드 없음" || echo "   ⚠ [$a] $o 레코드가 남음(비용 없음, 다음 켜기 때 external-dns가 고침)"
  done
}
step_cluster() {
  stack_exists $NAME-cluster || { echo "   cluster 스택 없음"; return; }
  echo "   약 10~15분(노드그룹 → 클러스터)"
  aws cloudformation delete-stack --stack-name $NAME-cluster
  aws cloudformation wait stack-delete-complete --stack-name $NAME-cluster \
    || die "스택 삭제 실패 → 비용이 계속 날 수 있음. 콘솔 CloudFormation 이벤트 확인"
  echo "   ✅ cluster 스택 삭제"
}
step_check() { bash "$SVC/ops/check/check-keep.sh" post || die "남은 자원 있음(위 ❌ 목록)"; }

echo "app-bird-3 끄기"
run_steps \
  "apps|앱 ApplicationSet 삭제 → Ingress·ALB 정리 시작" \
  "alb|ALB 0개까지 기다림(남으면 멈춤)" \
  "dns|앱별 원본 레코드 정리 확인" \
  "cluster|cluster 스택 삭제(EKS·노드그룹·Pod Identity)" \
  "check|끄기 뒤 점검(check-keep post)"
((list || dry)) || { echo; echo "끝. 클러스터 비용 0."; }
