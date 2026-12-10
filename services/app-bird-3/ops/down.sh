#!/usr/bin/env bash
# app-bird-3 끄기(lab-D029, runbook 4-4 F 2026-12-04 실측 순서). 비용 나는 cluster 스택만 지우고 나머지는 남긴다.
# CloudShell에서 저장소 맨 위로부터: bash services/app-bird-3/ops/down.sh [옵션]   옵션은 up.sh와 같다(--list·--pause·--only·--skip·--from·--to·--dry-run)
# 지우기 수준(lab-D036, 기본 cluster = 비용 드는 것만):
#   --level app    + 앱별 app·edge 스택(CloudFront·레코드 등). 남김 자원(버킷·인증서·파드 역할)은 남음
#   --level data   + 앱별 data 스택. 남김 자원(테이블·ECR)은 남음
#   --level all    + base 스택과 그 자원 전부(VPC·서브넷·역할 7개·Loki 버킷과 로그·실행 템플릿) + 비밀 헤더 SSM(켤 때 다시 만듦).
#                  --purge all 필요, 'app-bird-3' 직접 입력(또는 CONFIRM_ALL=app-bird-3) 확인. 다시 켜면 up.sh가 전부 새로 만든다
#   --purge a,b|all  남김 자원 중 골라 지움: frontend cflogs cert podrole(app 이상), dynamodb ecr(data 이상). all = 그 수준의 전부
#     dynamodb는 백업 버킷에 JSON 백업(지운 시각 이름) → 건수 확인 → 테이블 이름 직접 입력(또는 CONFIRM=<테이블>) 뒤 삭제
#     frontend·ecr은 백업 없이 지우고 지운 기록을 남김(다시 만들기: Actions app-bird-3-frontend·app-bird-3-image)
#   백업 버킷(app-bird-3-backup)과 손으로 할 것(ops/manual.yaml)은 어떤 수준에서도 지우지 않음. 배포 키 SSM도 손 항목이라 남김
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
# --- 지우기 수준(lab-D036, lab-Q44 ⑤⑦⑨). 이름은 설정에서 계산해 몇 번 다시 돌려도 같다(없으면 건너뜀) ---
APP_KEYS=" frontend cflogs cert podrole "; DATA_KEYS=" dynamodb ecr "
picked() { [[ $purge == *",all,"* || $purge == *",$1,"* ]]; }
check_level() {   # 잘못 고른 조합은 아무것도 지우기 전에 멈춘다
  local k; for k in ${purge//,/ }; do
    [[ $k == all ]] && continue
    [[ $APP_KEYS$DATA_KEYS == *" $k "* ]] || die "--purge 모르는 항목 '$k'(가능:$APP_KEYS$DATA_KEYS)"
    [[ $DATA_KEYS == *" $k "* && $level != data && $level != all ]] && die "--purge $k 는 --level data 또는 all 과 함께"
    [[ $level == cluster ]] && die "--purge 는 --level app 또는 data 와 함께"
  done
  # ③(남은 자원 가져오기) 전까지: 이름이 고정된 남김 자원을 남기면 다시 켤 때 같은 이름으로 만들다 실패한다 → 함께 지우게 함
  local need=" frontend cflogs podrole " k; [[ $level == data || $level == all ]] && need+="dynamodb ecr "
  [[ $level == cluster ]] && return 0
  for k in $need; do picked "$k" || die "--level $level 은 지금 --purge 에 $k 도 필요(남기면 다시 켤 때 이름이 겹쳐 실패, lab-Q44 ③ 전). 전부: --purge all"; done
  return 0
}
del_stack() {   # $1 스택 $2 리전
  stack_exists "$1" "$2" || { echo "   $1 없음"; return; }
  aws cloudformation delete-stack --region "$2" --stack-name "$1"
  aws cloudformation wait stack-delete-complete --region "$2" --stack-name "$1" || die "$1 삭제 실패(콘솔 CloudFormation 이벤트)"
  echo "   ✅ $1 삭제(남김 자원은 남음)"
}
step_stacks() {
  [[ $level == cluster ]] && { echo "   --level cluster: 스택은 남김"; return; }
  local a; for a in $(cfg apps); do
    del_stack $NAME-app-$a "$AWS_REGION"        # CloudFront 지우기에 15분쯤 걸릴 수 있음
    del_stack $NAME-app-$a-edge "$EDGE_REGION"
    [[ $level == data || $level == all ]] && del_stack $NAME-app-$a-data "$AWS_REGION"
  done; return 0
}
cert_arn() { aws acm list-certificates --region "$2" --query "CertificateSummaryList[?DomainName=='$1'].CertificateArn | [0]" --output text; }
del_role() {
  aws iam get-role --role-name "$1" >/dev/null 2>&1 || { echo "   역할 $1 없음"; return; }
  local p; for p in $(aws iam list-role-policies --role-name "$1" --query PolicyNames --output text); do aws iam delete-role-policy --role-name "$1" --policy-name "$p"; done
  for p in $(aws iam list-attached-role-policies --role-name "$1" --query 'AttachedPolicies[].PolicyArn' --output text); do aws iam detach-role-policy --role-name "$1" --policy-arn "$p"; done
  for p in $(aws iam list-instance-profiles-for-role --role-name "$1" --query 'InstanceProfiles[].InstanceProfileName' --output text); do
    aws iam remove-role-from-instance-profile --instance-profile-name "$p" --role-name "$1" 2>/dev/null || echo "   ⚠ 인스턴스 프로파일 $p 에서 $1 빼기 실패(권한 밖 이름, 루트로)"; done
  aws iam delete-role --role-name "$1" && echo "   ✅ 역할 $1 삭제"
}
step_purge() {
  [[ -z $purge ]] && { echo "   --purge 없음: 남김 자원은 그대로(다시 켜면 이어서 씀)"; return; }
  local a b c t ans
  export BACKUP_CMD="down.sh --level $level --purge ${purge//,/ }"
  for a in $(cfg apps); do
    b=$(cfg get "$a" web.frontendBucket)
    if picked frontend && [[ -n $b ]]; then
      python3 "$OPS/backup.py" mark "frontend-$a" "화면 파일 버킷 $b (다시 만들기: Actions app-bird-3-frontend)"
      python3 "$OPS/backup.py" empty "$b"; aws s3api delete-bucket --bucket "$b" 2>/dev/null && echo "   ✅ 버킷 $b 삭제(화면 파일, 백업 없음)"
    fi
    if picked cflogs && [[ -n $b ]]; then
      python3 "$OPS/backup.py" empty "$b-cflogs"; aws s3api delete-bucket --bucket "$b-cflogs" 2>/dev/null && echo "   ✅ 버킷 $b-cflogs 삭제(접속 로그, 버림)"
    fi
    if picked cert; then
      for c in "$(cfg get "$a" web.originDomain)|$AWS_REGION" "$(cfg get "$a" web.domain)|$EDGE_REGION"; do
        [[ ${c%%|*} ]] || continue
        t=$(cert_arn "${c%%|*}" "${c#*|}"); [[ $t == arn:* ]] || { echo "   인증서 ${c%%|*} 없음"; continue; }
        aws acm delete-certificate --region "${c#*|}" --certificate-arn "$t" && echo "   ✅ 인증서 ${c%%|*}(${c#*|}) 삭제(다시 켜면 새로 발급)"
      done
    fi
    picked podrole && del_role "$NAME-$a"
    t=$(cfg get "$a" table)
    if picked dynamodb && [[ -n $t ]]; then
      if aws dynamodb describe-table --table-name "$t" >/dev/null 2>&1; then
        python3 "$OPS/backup.py" save "$t" >/tmp/backup.out || die "[$a] $t 백업 실패 → 테이블을 지우지 않음"
        head -n -1 /tmp/backup.out
        if [[ ${CONFIRM:-} != "$t" ]]; then
          read -r -p "   테이블을 지우려면 이름 '$t'을(를) 그대로 입력: " ans </dev/tty || ans=""
          [[ $ans == "$t" ]] || die "[$a] 이름이 달라 $t 를 지우지 않음(백업은 남음: $(tail -n 1 /tmp/backup.out))"
        fi
        aws dynamodb update-table --table-name "$t" --no-deletion-protection-enabled >/dev/null
        aws dynamodb delete-table --table-name "$t" >/dev/null && aws dynamodb wait table-not-exists --table-name "$t"
        echo "   ✅ 테이블 $t 삭제(백업 $(tail -n 1 /tmp/backup.out), 다시 켜면 data 단계가 되살림)"
      else echo "   테이블 $t 없음"; fi
    fi
    if picked ecr; then
      if aws ecr describe-repositories --repository-names "$NAME/$a" >/dev/null 2>&1; then
        python3 "$OPS/backup.py" mark "ecr-$a" "ECR $NAME/$a 이미지 (다시 만들기: Actions app-bird-3-image)"
        aws ecr delete-repository --repository-name "$NAME/$a" --force >/dev/null && echo "   ✅ ECR $NAME/$a 삭제(이미지 백업 없음)"
      else echo "   ECR $NAME/$a 없음"; fi
    fi
  done; return 0
}
# --level all: base 자원은 모두 남김(Retain) 설정이라 스택만 지우면 남는다 → 스택을 지운 뒤 이름·태그로 찾아 직접 지운다(lab-D036 k).
# 이름으로 찾으므로 스택이 이미 없고 자원만 남은 경우에도 같게 동작(몇 번 다시 돌려도 같음)
del_vpc() {   # $1 VPC ID. 남은 네트워크 인터페이스가 있으면(ALB·노드 잔재) 지우지 않고 멈춤
  local v=$1 x n
  n=$(aws ec2 describe-network-interfaces --filters Name=vpc-id,Values=$v --query 'length(NetworkInterfaces)' --output text)
  [[ $n == 0 ]] || die "VPC $NAME 에 네트워크 인터페이스 ${n}개가 남음 → VPC를 지우지 않고 멈춤(aws ec2 describe-network-interfaces --filters Name=vpc-id,Values=<VPC>)"
  x=$(aws ec2 describe-vpc-endpoints --filters Name=vpc-id,Values=$v --query 'VpcEndpoints[].VpcEndpointId' --output text)
  if [[ -n $x ]]; then aws ec2 delete-vpc-endpoints --vpc-endpoint-ids $x >/dev/null
    for n in $(seq 1 30); do [[ -z $(aws ec2 describe-vpc-endpoints --filters Name=vpc-id,Values=$v Name=vpc-endpoint-state,Values=available,deleting --query 'VpcEndpoints[].VpcEndpointId' --output text) ]] && break; sleep 5; done
  fi
  for x in $(aws ec2 describe-internet-gateways --filters Name=attachment.vpc-id,Values=$v --query 'InternetGateways[].InternetGatewayId' --output text); do
    aws ec2 detach-internet-gateway --internet-gateway-id $x --vpc-id $v; aws ec2 delete-internet-gateway --internet-gateway-id $x; done
  for x in $(aws ec2 describe-subnets --filters Name=vpc-id,Values=$v --query 'Subnets[].SubnetId' --output text); do aws ec2 delete-subnet --subnet-id $x; done
  for x in $(aws ec2 describe-route-tables --filters Name=vpc-id,Values=$v --query 'RouteTables[?!(Associations[?Main])].RouteTableId' --output text); do aws ec2 delete-route-table --route-table-id $x; done
  for x in $(aws ec2 describe-security-groups --filters Name=vpc-id,Values=$v --query "SecurityGroups[?GroupName!='default'].GroupId" --output text); do aws ec2 delete-security-group --group-id $x; done
  aws ec2 delete-vpc --vpc-id $v && echo "   ✅ VPC $NAME 삭제(서브넷·게이트웨이·엔드포인트 포함)"
}
step_base() {
  [[ $level == all ]] || { echo "   --level $level: base는 남김"; return; }
  cluster_exists && die "클러스터가 아직 있음 → base를 지우지 않음"
  if [[ ${CONFIRM_ALL:-} != "$NAME" ]]; then
    local ans; read -r -p "   base(VPC·역할·Loki 로그)까지 지우려면 '$NAME' 그대로 입력: " ans </dev/tty || ans=""
    [[ $ans == "$NAME" ]] || die "입력이 달라 base를 지우지 않음"
  fi
  local v n   # 지우기 전에 먼저: VPC에 남은 네트워크 인터페이스(ALB·노드 잔재)가 있으면 아무것도 지우지 않고 멈춤
  for v in $(aws ec2 describe-vpcs --filters Name=tag:Name,Values=$NAME --query 'Vpcs[].VpcId' --output text); do
    n=$(aws ec2 describe-network-interfaces --filters Name=vpc-id,Values=$v --query 'length(NetworkInterfaces)' --output text)
    [[ $n == 0 ]] || die "VPC $NAME 에 네트워크 인터페이스 ${n}개가 남음 → base를 지우지 않고 멈춤(aws ec2 describe-network-interfaces --filters Name=vpc-id,Values=<VPC>)"
  done
  export BACKUP_CMD="down.sh --level all --purge ${purge//,/ }"
  del_stack $NAME-base "$AWS_REGION"
  local x r
  x=$(awk '/BucketName: app-bird-3-loki/{print $2}' "$CFN/base.yaml")
  if aws s3api head-bucket --bucket "$x" >/dev/null 2>&1; then
    python3 "$OPS/backup.py" mark loki "Loki 로그 버킷 $x (로그는 버림, 다시 켜면 base 단계가 빈 버킷을 만듦)"
    python3 "$OPS/backup.py" empty "$x"; aws s3api delete-bucket --bucket "$x" && echo "   ✅ 버킷 $x 삭제(로그 버림)"
  else echo "   Loki 버킷 없음"; fi
  aws ec2 delete-launch-template --launch-template-name $NAME-node >/dev/null 2>&1 && echo "   ✅ 실행 템플릿 $NAME-node 삭제" || echo "   실행 템플릿 없음"
  for r in eks-cluster eks-node lbc external-dns loki grafana karpenter; do del_role "$NAME-$r"; done
  for x in $(aws ec2 describe-vpcs --filters Name=tag:Name,Values=$NAME --query 'Vpcs[].VpcId' --output text); do del_vpc "$x"; done
  for x in $(cfg secrets | cut -d" " -f2); do
    aws ssm delete-parameter --name "$x" 2>/dev/null && echo "   ✅ SSM $x 삭제(켤 때 무작위로 다시 만듦)"; done
  return 0
}
step_check() {   # cluster 수준은 남아야 할 것까지(post), 그보다 깊으면 비용 남을 위험만(cost)
  [[ $level == cluster ]] && { bash "$SVC/ops/check/check-keep.sh" post || die "남은 자원 있음(위 ❌ 목록)"; return; }
  bash "$SVC/ops/check/check-keep.sh" cost || die "비용 나는 자원이 남음(위 ❌ 목록)"
}

((list)) || check_level
echo "app-bird-3 끄기(수준 $level${purge:+, 지움:${purge//,/ }})"
run_steps \
  "apps|앱 ApplicationSet 삭제 → Ingress·ALB 정리 시작" \
  "alb|ALB 0개까지 기다림(남으면 멈춤)" \
  "karpenter|Karpenter 앱 노드 0개 → 노드 설정 삭제(인스턴스 프로파일 정리)" \
  "dns|앱별 원본 레코드 정리 확인" \
  "logs|Loki 정상 종료로 남은 로그를 S3에 올림(남으면 멈춤)" \
  "cluster|cluster 스택 삭제(EKS·노드그룹·Pod Identity)" \
  "stacks|--level app·data·all: 앱별 app·edge(·data) 스택 삭제(남김 자원은 남음)" \
  "purge|--purge: 고른 남김 자원 삭제(DynamoDB는 백업 뒤)" \
  "base|--level all: base 스택과 자원 전부(VPC·역할·Loki 버킷·실행 템플릿)·비밀 헤더 삭제" \
  "check|끄기 뒤 점검(cluster: check-keep post, 그보다 깊으면 cost)"
((list || dry)) || { echo; echo "끝. 클러스터 비용 0."; }
