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
step_karpenter() {   # Karpenter가 띄운 앱 노드를 스택보다 먼저 지운다(lab-D011, D033). 스택을 먼저 지우면 컨트롤러가 사라져 EC2가 남는다
  cluster_exists || { echo "   클러스터 없음"; return; }
  aws eks update-kubeconfig --name $NAME >/dev/null
  kubectl get crd nodeclaims.karpenter.sh >/dev/null 2>&1 || { echo "   Karpenter 없음"; return; }
  # 앱이 이미 지워져 대기 파드가 없으므로 다시 띄우지 않는다. nodeclaim을 지우면 Karpenter가 drain → EC2 종료
  kubectl delete nodeclaims --all --timeout=300s || die "nodeclaim 삭제 실패(kubectl -n karpenter logs deploy/karpenter)"
  local i n
  for i in $(seq 1 30); do
    n=$(aws ec2 describe-instances --filters Name=tag:karpenter.sh/discovery,Values=$NAME Name=instance-state-name,Values=pending,running,stopping,shutting-down \
      --query 'length(Reservations[].Instances[])' --output text)
    echo "   Karpenter EC2 ${n}개"; [[ $n == 0 ]] && break; sleep 10
  done
  ((n == 0)) || die "Karpenter EC2가 5분 넘게 남음 → 스택을 지우지 않고 멈춤(kubectl -n karpenter logs deploy/karpenter)"
  # 노드 설정(EC2NodeClass)을 컨트롤러가 살아 있을 때 지워야 Karpenter가 만든 인스턴스 프로파일(IAM, 스택 밖)도 지운다(lab-Q44 ⑥, 실험 26).
  # ArgoCD가 다시 만들지 않게 동기화를 먼저 멈춘다(logs 단계도 멈춤, 어차피 다음 단계에서 클러스터째 지운다)
  kubectl -n argocd scale statefulset argocd-application-controller --replicas=0 >/dev/null 2>&1 || true
  kubectl delete nodepools.karpenter.sh --all --timeout=120s >/dev/null || die "nodepool 삭제 실패(kubectl -n karpenter logs deploy/karpenter)"
  kubectl delete ec2nodeclasses.karpenter.k8s.aws --all --timeout=180s >/dev/null || die "EC2NodeClass 삭제 실패(인스턴스 프로파일 정리 안 됨, kubectl -n karpenter logs deploy/karpenter)"
  n=$(aws iam list-instance-profiles --path-prefix /karpenter/ --query "length(InstanceProfiles[?contains(Path,'/$NAME/')])" --output text)
  echo "   Karpenter 인스턴스 프로파일 ${n}개"
}
step_dns() {   # 화면 있는 앱의 원본 레코드(external-dns가 지움). 남아도 비용은 없다
  local a o z i r
  for a in $(cfg apps); do
    o=$(cfg get "$a" web.originDomain); [[ -n $o ]] || continue
    z=$(cfg get "$a" web.hostedZoneId)
    for i in $(seq 1 12); do
      r=$(aws route53 list-resource-record-sets --hosted-zone-id "$z" --query "ResourceRecordSets[?Name=='$o.'&&Type=='A'].Type" --output text)
      [[ -z $r ]] && break; sleep 10
    done
    [[ -z $r ]] && echo "   ✅ [$a] $o 레코드 없음" || echo "   ⚠ [$a] $o 레코드가 남음(비용 없음, 다음 켜기 때 external-dns가 고침)"
  done
}
step_logs() {   # Loki를 권한·노드가 살아 있을 때 정상 종료시켜 메모리·WAL 로그를 S3에 올린다(12-09 실험 13: 스택 삭제 때 권한이 먼저 지워져 약 10분 유실)
  cluster_exists || { echo "   클러스터 없음"; return; }
  aws eks update-kubeconfig --name $NAME >/dev/null
  kubectl -n monitoring get statefulset loki >/dev/null 2>&1 || { echo "   Loki 없음"; return; }
  # ArgoCD가 Loki를 다시 1개로 되돌리지 않게 동기화를 먼저 멈춘다(어차피 다음 단계에서 클러스터째 지운다)
  kubectl -n argocd scale statefulset argocd-application-controller --replicas=0
  kubectl -n monitoring scale statefulset loki --replicas=0
  kubectl -n monitoring wait --for=delete pod/loki-0 --timeout=180s \
    && echo "   ✅ Loki 정상 종료(flush_on_shutdown)" \
    || die "loki-0이 3분 넘게 남음 → 스택을 지우지 않고 멈춤(kubectl -n monitoring logs loki-0)"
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
  "karpenter|Karpenter 앱 노드 0개 → 노드 설정 삭제(인스턴스 프로파일 정리)" \
  "dns|앱별 원본 레코드 정리 확인" \
  "logs|Loki 정상 종료로 남은 로그를 S3에 올림(남으면 멈춤)" \
  "cluster|cluster 스택 삭제(EKS·노드그룹·Pod Identity)" \
  "check|끄기 뒤 점검(check-keep post)"
((list || dry)) || { echo; echo "끝. 클러스터 비용 0."; }
