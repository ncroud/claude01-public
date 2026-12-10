#!/usr/bin/env bash
# app-bird-3 켜기(lab-D029). 손으로 한 절차(runbook 4-2·4-4·4-5·4-6, 2026-12-04 실측)를 순서대로 묶었다.
# CloudShell(사용자 lab, 서울)에서 저장소 맨 위로부터: bash services/app-bird-3/ops/up.sh [옵션]
#   (옵션 없음)        전부 자동
#   --list            단계 목록만 보기
#   --pause           단계마다 물어봄(Enter 실행 / s 건너뜀 = 그 단계는 손으로 / q 그만)
#   --only a,b        그 단계만      --skip a,b  그 단계 빼고(손으로 할 때)
#   --from a / --to a 어디서부터·어디까지      --dry-run  실행하지 않고 순서만
#   값: 공통 services/app-bird-3/settings.yaml, 앱별 cluster/apps/<앱>/app.yaml(aws). 보기: python3 services/app-bird-3/ops/config.py show
#   환경 변수(이번 한 번만 바꿀 때): APP=<앱>(앱 단계를 그 앱만), K8S_VERSION(settings.yaml cluster.kubernetesVersion보다 우선),
#   --orphan stop|import  스택은 없는데 남김 자원이 남았을 때: stop(기본) = 목록 보이고 멈춤, import = 스택으로 가져와 그대로 씀(lab-Q44 ③)
#     RESTORE=<UTC 시각>|none(빈 테이블을 되살릴 백업, 기본 가장 최근. 목록: python3 services/app-bird-3/ops/backup.py list <테이블>)
# 비용: cluster 단계부터 시간당 약 0.22달러(infra 10-8). 모든 단계는 다시 돌려도 결과가 같다.
source "$(dirname "$0")/steps.sh"
parse_opts "$@"

# 남아야 할 것(check-keep pre: A·B, 앱 이미지 포함) + 손으로 할 것(ops/manual.yaml).
# check 단계에서는 빠진 것을 경고만 하고 지나가고(그사이 base~app이 만들거나 이미지 빌드를 돌릴 수 있게),
# cluster 단계 직전에 다시 확인해 빠진 것이 있으면 멈춘다(비용 나기 전, 사용자 2026-12-10, lab-Q44 ②⑧).
# 앱 이미지가 없을 때 무엇을 하면 되는지(lab-Q44 빈틈 4). 이미지 워크플로는 빌드 뒤 매니페스트 태그를 main에 커밋하므로
# CloudShell 저장소가 예전 태그를 보고 있으면 git pull이 필요하다. 조회만 하고 저장소는 바꾸지 않는다.
KFILE=services/app-bird-3/cluster/apps/%s/base/kustomization.yaml
tag_of() { { grep -A1 "name: $NAME/$1\$" || true; } | sed -n 's/.*newTag: "\(.*\)"/\1/p'; }   # 표준 입력의 kustomization에서 태그
has_image() { aws ecr describe-images --repository-name "$NAME/$1" --image-ids imageTag="$2" >/dev/null 2>&1; }
image_hint() {
  local a=$1 f lt rt w; f=$(printf "$KFILE" "$a")
  lt=$(tag_of "$a" <"$ROOT/$f"); [[ -n $lt ]] || return 0
  has_image "$a" "$lt" && return 0
  w=$(python3 "$OPS/backup.py" why "ecr-$a" 2>/dev/null)
  echo "   ℹ [$a] 앱 이미지 $NAME/$a:$lt 없음${w:+ — $w}"
  git -C "$ROOT" fetch -q origin main 2>/dev/null && rt=$(git -C "$ROOT" show "origin/main:$f" 2>/dev/null | tag_of "$a")
  if [[ -n $rt && $rt != "$lt" ]] && has_image "$a" "$rt"; then
    echo "     → main에는 이미 새 태그 $rt 이미지가 있음: git pull 하고 bash services/app-bird-3/ops/up.sh --from cluster"
  elif [[ -n $rt && $rt != "$lt" ]]; then
    echo "     → main 태그는 $rt(아직 ECR에 없음): Actions app-bird-3-image 가 끝나기를 기다린 뒤 git pull → up.sh --from cluster"
  else
    echo "     → ① GitHub Actions → app-bird-3-image → Run workflow(main) ② 끝나면(빌드 + main에 태그 커밋, 약 5분) git pull ③ bash services/app-bird-3/ops/up.sh --from cluster"
  fi
}
# 도구: kubectl은 CloudShell 기본. helm이 없으면(새 CloudShell) 고정 버전을 ~/bin에 받아 둔다(steps.sh가 PATH에 넣음).
# argocd 단계(클러스터 비용이 나는 중)에서 멈추지 않게 비용 나기 전에 준비하고, 끝내 없으면 cluster 직전에 멈춘다(lab-Q44 대책 2).
HELM_VERSION=v3.16.4
ensure_tools() {
  command -v helm >/dev/null && { echo "   helm $(helm version --short 2>/dev/null) 있음"; return 0; }
  local arch d u; case $(uname -m) in x86_64) arch=amd64;; aarch64|arm64) arch=arm64;; *) echo "   ⚠ helm 자동 설치 못 함(CPU $(uname -m))"; return 0;; esac
  d=$(mktemp -d); u=https://get.helm.sh/helm-$HELM_VERSION-linux-$arch.tar.gz
  if curl -fsSL "$u" -o "$d/h.tgz" && curl -fsSL "$u.sha256sum" -o "$d/h.sha" \
     && [[ $(sha256sum "$d/h.tgz" | cut -d' ' -f1) == "$(cut -d' ' -f1 "$d/h.sha")" ]] \
     && tar -xzf "$d/h.tgz" -C "$d" "linux-$arch/helm" && mkdir -p "$HOME/bin" && install -m 755 "$d/linux-$arch/helm" "$HOME/bin/helm"; then
    echo "   helm 없음 → $HELM_VERSION 을 ~/bin 에 설치(체크섬 확인)"
  else echo "   ⚠ helm 자동 설치 실패(네트워크·체크섬) → cluster 직전에 다시 확인"; fi
  rm -rf "$d"; return 0
}
# AWS 쪽 사전 확인(사용자 2026-12-10): 클러스터를 만들다 실패하는 흔한 원인 세 가지를 비용 나기 전에 본다.
# ❌면 1을 돌려준다. 볼 권한·명령이 없으면 ⚠ 확인 불가로 지나감(멈추지 않음)
aws_preflight() {
  local bad=0 v st q need cap t n pv
  echo "== AWS 사전 확인(버전·스팟 역할·vCPU 한도) =="
  # 1) Kubernetes 버전: 설정 → 기존 cluster 스택 값 → AWS 기본. 지원 끝난 버전이면 클러스터 생성 실패
  v=${K8S_VERSION:-$(cfg p cluster.kubernetesVersion)}
  [[ -z $v || $v == None ]] && stack_exists $NAME-cluster && v=$(aws cloudformation describe-stacks --stack-name $NAME-cluster --query "Stacks[0].Parameters[?ParameterKey=='KubernetesVersion'].ParameterValue" --output text 2>/dev/null)
  if [[ -z $v || $v == None ]]; then echo "  ✅ Kubernetes 버전: 지정 없음 → AWS 기본 버전 사용"
  elif st=$(aws eks describe-cluster-versions --cluster-versions "$v" --query 'clusterVersions[0].versionStatus' --output text 2>/dev/null); then
    case $st in STANDARD_SUPPORT|EXTENDED_SUPPORT) echo "  ✅ Kubernetes $v ($st)";;
      None|"") echo "  ❌ Kubernetes $v: EKS에서 만들 수 없는 버전 → settings.yaml cluster.kubernetesVersion 또는 K8S_VERSION"; bad=1;;
      *) echo "  ❌ Kubernetes $v: 상태 $st → 지원 버전으로"; bad=1;; esac
  else echo "  ⚠ Kubernetes 버전: 확인 불가(aws eks describe-cluster-versions, CLI가 오래됨?)"; fi
  # 2) 스팟 서비스 연결 역할: 계정에서 처음 스팟을 띄울 때 필요. 없으면 만든다(비용 0, AWS가 관리하는 역할)
  cap=$(cfg p cluster.capacity)
  if [[ $cap == SPOT ]]; then
    if aws iam get-role --role-name AWSServiceRoleForEC2Spot >/dev/null 2>&1; then echo "  ✅ 스팟 서비스 연결 역할 있음"
    elif aws iam create-service-linked-role --aws-service-name spot.amazonaws.com >/dev/null 2>&1; then echo "  ✅ 스팟 서비스 연결 역할 없음 → 만듦"
    else echo "  ❌ 스팟 서비스 연결 역할 없음, 만들기 실패(권한 iam:CreateServiceLinkedRole)"; bad=1; fi
  else echo "  ✅ 스팟 안 씀(capacity $cap): 스팟 역할 필요 없음"; fi
  # 3) vCPU 한도: 앱 노드 최대 + 관리 노드 + Karpenter 상한. 지금 계정에서 이미 쓰는 양은 빼지 않는다(꺼 둔 상태 기준)
  vc() { aws ec2 describe-instance-types --instance-types "$1" --query 'InstanceTypes[0].VCpuInfo.DefaultVCpus' --output text 2>/dev/null; }
  t=$(cfg p cluster.nodeTypes | tr -d "[]' " | cut -d, -f1); n=$(vc "$t")
  pv=$(cfg p cluster.platformNodes.types | tr -d "[]' " | cut -d, -f1); pv=$(vc "$pv")
  if [[ $n =~ ^[0-9]+$ && $pv =~ ^[0-9]+$ ]]; then
    need=$(( $(cfg p cluster.nodeMax) * n + $(cfg p cluster.platformNodes.desired) * pv + $(cfg p cluster.karpenter.cpuLimit) ))
    [[ $cap == SPOT ]] && q=L-34B43A08 || q=L-1216C47A
    q=$(aws service-quotas get-service-quota --service-code ec2 --quota-code $q --query Quota.Value --output text 2>/dev/null)
    if [[ $q =~ ^[0-9.]+$ ]]; then
      if (( ${q%.*} >= need )); then echo "  ✅ vCPU 한도 ${q%.*} ≥ 필요 최대 ${need} ($cap)"
      else echo "  ❌ vCPU 한도 ${q%.*} < 필요 최대 ${need} ($cap) → Service Quotas에서 한도 늘리기 요청(EC2, $([[ $cap == SPOT ]] && echo 'All Standard Spot Instance Requests' || echo 'Running On-Demand Standard instances'))"; bad=1; fi
    else echo "  ⚠ vCPU 한도: 확인 불가(service-quotas 권한·응답 없음)"; fi
  else echo "  ⚠ vCPU 한도: 노드 종류의 vCPU를 못 읽음($t)"; fi
  return $bad
}
gate() {   # $1 warn|stop
  local ok=1 c
  for c in kubectl helm; do command -v $c >/dev/null || { echo "  ❌ 도구 $c 없음(CloudShell, argocd 단계에 필요)"; ok=0; }; done
  bash "$SVC/ops/check/check-keep.sh" pre || ok=0
  bash "$SVC/ops/check/check-manual.sh" || ok=0
  aws_preflight || ok=0
  ((ok)) && return 0
  [[ $1 == warn ]] && { echo "   ⚠ 위 ❌는 지금은 경고만: cluster 단계 직전에 다시 확인하고 그때도 있으면 멈춤(troubleshooting.md, 배포 키 runbook 4-5 B, 이미지는 Actions app-bird-3-image → 끝나면 git pull)"; return 0; }
  local a; for a in $(cfg apps); do image_hint "$a"; done
  die "cluster 단계 직전 점검 실패(위 ❌) → 클러스터를 만들지 않음(비용 0). 채운 뒤: bash services/app-bird-3/ops/up.sh --from cluster"
}
step_check() {   # app.yaml 형식(틀리면 멈춤) + 비밀 헤더 자동 생성 + 남아야 할 것·손으로 할 것(경고만)
  cfg check || die "app.yaml aws 블록 오류"
  bash "$SVC/ops/check/check-manual.sh" start || die "완전 기본이 안 됨 → 아무것도 만들지 않고 멈춤(손으로 먼저: runbook 0장, 루트 계정만 있을 때도 여기서 안내)"
  origin_verify
  ensure_tools
  # 같은 실행에서 ready 단계가 돌면 전체 점검은 거기서 한 번만(스택을 만든 뒤라 더 정확, 약 40초 절약). --to app 등 ready 전에 끝나면 여기서 경고만
  if will_ready; then echo "   전체 점검(남아야 할 것·손 항목·AWS 사전 확인)은 ready 단계에서 한 번(빠지면 그때 멈춤)"; else gate warn; fi
}
will_ready() {
  [[ $skip == *",ready,"* ]] && return 1
  [[ -n $only && $only != *",ready,"* ]] && return 1
  case $to in check|backup|base|data|edge|app) return 1;; esac
  return 0
}
# 앱별 CloudFront→ALB 비밀 헤더(app.yaml web.originVerifyParam): 없으면 무작위로 만들고, 있으면 그대로 둔다(lab-Q44 ①).
# 값은 출력하지 않는다. CloudFront(app 단계)와 ALB 규칙(argocd 단계 install.sh)이 같은 SSM 값을 읽어 저절로 맞는다.
origin_verify() {
  local a n
  for a in $(cfg apps); do
    n=$(cfg get "$a" web.originVerifyParam); [[ -n $n ]] || continue
    if aws ssm get-parameter --name "$n" --query Parameter.Name --output text >/dev/null 2>&1; then
      echo "   [$a] 비밀 헤더 $n 있음"; continue
    fi
    aws ssm put-parameter --name "$n" --type SecureString --value "$(openssl rand -hex 24)" \
      --tags Key=Service,Value=$NAME Key=App,Value="$a" Key=ManagedBy,Value=up.sh >/dev/null \
      || die "[$a] 비밀 헤더 $n 만들기 실패(권한: ssm:PutParameter·AddTagsToResource)"
    echo "   [$a] 비밀 헤더 $n 없음 → 무작위로 만듦"
    cluster_exists && echo "   ⚠ [$a] 클러스터가 켜져 있음: app·argocd 단계를 함께 돌려야 CloudFront와 ALB 값이 맞음(한쪽만 돌리면 403)"
  done
}
# 스택이 없는데 그 남김 자원이 남아 있으면(지우기 수준 app·data·all에서 --purge 안 한 것 등): --orphan stop(기본)은 목록을 보이고 멈춤,
# --orphan import는 남은 자원을 스택으로 가져온 뒤 이어서 일반 배포(lab-Q44 ③, lab-D036 a·b). 스택이 있으면 아무것도 안 함
orphans() {   # $1 스택 $2 템플릿 $3 리전 [매개변수...]
  stack_exists "$1" "$3" && return 0
  local s=$1 t=$2 r=$3; shift 3
  local c=0; python3 "$OPS/orphan.py" find "$s" "$t" "$r" "$@" || c=$?
  ((c == 0)) && { echo "   $s 없음, 남은 자원 없음 → 새로 만듦"; return 0; }
  ((c == 3)) || die "$s 남은 자원 확인 실패"
  [[ $orphan == import ]] || die "남은 자원을 그대로 쓰려면: 같은 명령에 --orphan import (지우고 새로 만들려면 down.sh --level … --purge 로 지운 뒤 다시)"
  python3 "$OPS/orphan.py" import "$s" "$t" "$r" "$@" || die "$s 가져오기 실패(위 안내)"
}
step_backup() { orphans $NAME-backup backup.yaml "$AWS_REGION"; deploy $NAME-backup backup.yaml "$AWS_REGION"; }   # 백업 버킷(어떤 지우기에서도 남김, lab-D036 f)
step_base() {
  local p=()
  local c d; c=$(cfg p network.subnetCidrC); d=$(cfg p network.subnetCidrD)
  if ! stack_exists $NAME-base && [[ -z $c || -z $d ]]; then   # 처음: 손으로 만든 서브넷이 있으면 그 값을 읽어 쓴다(가져오기와 같은 값)
    c=$(aws ec2 describe-subnets --filters Name=tag:Name,Values=$NAME-public-${AWS_REGION}c --query 'Subnets[0].CidrBlock' --output text 2>/dev/null)
    d=$(aws ec2 describe-subnets --filters Name=tag:Name,Values=$NAME-public-${AWS_REGION}d --query 'Subnets[0].CidrBlock' --output text 2>/dev/null)
    [[ $c == */* && $d == */* ]] || die "base 첫 배포: settings.yaml network.subnetCidrC·D를 적는다(기존 서브넷 없음)"
    echo "   기존 서브넷 값 사용: $c, $d (settings.yaml에 적어 두면 다음부터 이 조회 생략)"
  fi
  [[ -n $c ]] && p+=(SubnetCidrC="$c" SubnetCidrD="$d")
  p+=(VpcCidr="$(cfg p network.vpcCidr)" AlbSubnetCidrC="$(cfg p network.albSubnetCidrC)" AlbSubnetCidrD="$(cfg p network.albSubnetCidrD)" DnsZoneIds="$(cfg zones)")
  orphans $NAME-base base.yaml "$AWS_REGION" "${p[@]}"
  deploy $NAME-base base.yaml "$AWS_REGION" "${p[@]}"
}
# 앱 단계는 app.yaml aws 블록이 있는 앱마다(ops/config.py). APP=<앱>을 주면 그 앱만.
apps() { if [[ -n ${APP:-} ]]; then echo "$APP"; else cfg apps; fi; }
params() { mapfile -t P < <(cfg params "$1" "$2"); }
step_data() {   # 테이블이 비어 있으면 백업에서 되살린다(데이터가 있으면 그대로, lab-D036 f)
  local a t; for a in $(apps); do
    params "$a" data; orphans $NAME-app-$a-data app-data.yaml "$AWS_REGION" "${P[@]}"; deploy $NAME-app-$a-data app-data.yaml "$AWS_REGION" "${P[@]}"
    t=$(cfg get "$a" table); [[ -n $t ]] && { python3 "$OPS/backup.py" restore "$t" "${RESTORE:-latest}" || die "[$a] $t 되살리기 실패"; }
  done
}
step_edge() {
  local a; for a in $(apps); do
    [[ -n $(cfg get "$a" web.domain) ]] || { echo "   [$a] 화면 없음 → 건너뜀"; continue; }
    params "$a" edge; orphans $NAME-app-$a-edge app-edge.yaml "$EDGE_REGION" "${P[@]}"; deploy $NAME-app-$a-edge app-edge.yaml "$EDGE_REGION" "${P[@]}"
  done
}
step_app() {
  local a b w cert ov
  for a in $(apps); do
    params "$a" app
    if [[ -n $(cfg get "$a" web.domain) ]]; then
      cert=$(out $NAME-app-$a-edge CertificateArn "$EDGE_REGION"); [[ $cert == arn:* ]] || die "[$a] edge 스택 인증서 출력 없음(edge 단계 먼저)"
      ov=$(aws ssm get-parameter --name "$(cfg get "$a" web.originVerifyParam)" --with-decryption --query Parameter.Value --output text) || die "[$a] SSM $(cfg get "$a" web.originVerifyParam) 없음(manual/README 비밀 값)"
      P+=(EdgeCertificateArn="$cert" OriginVerify="$ov")
    fi
    orphans $NAME-app-$a app.yaml "$AWS_REGION" "${P[@]}"
    deploy $NAME-app-$a app.yaml "$AWS_REGION" "${P[@]}"
  done
  unset ov P
  for a in $(apps); do   # 화면 파일이 없으면 알림만(클러스터와 상관없음, lab-D036 g)
    b=$(cfg get "$a" web.frontendBucket); [[ -n $b ]] || continue
    aws s3api head-object --bucket "$b" --key index.html >/dev/null 2>&1 && continue
    w=$(python3 "$OPS/backup.py" why "frontend-$a" 2>/dev/null)
    echo "   ⚠ [$a] 화면 파일 없음(${w:-지운 기록 없음, 원인 확인}) → Actions app-bird-3-frontend 실행"
  done
}
step_ready() {   # 비용 나기 직전 최종 확인만(아무것도 만들지 않음). up.sh --to ready = 비용 0으로 준비가 다 됐는지 확인(사용자 2026-12-10)
  gate stop; READY_OK=1
  echo "   ✅ 클러스터 준비 완료: 남아야 할 것·손으로 할 것·앱 이미지·도구·AWS 사전 확인 모두 됨(여기까지 비용 0). 켜기: bash services/app-bird-3/ops/up.sh --from cluster"
}
step_cluster() {
  if [[ -z ${READY_OK:-} ]]; then echo "   ▶ 클러스터 만들기 전 점검(빠진 것이 있으면 멈춤)"; gate stop; else echo "   (바로 앞 ready 단계에서 확인함)"; fi
  local v=${K8S_VERSION:-$(cfg p cluster.kubernetesVersion)} role
  [[ -z $v ]] && stack_exists $NAME-cluster && v=$(aws cloudformation describe-stacks --stack-name $NAME-cluster --query "Stacks[0].Parameters[?ParameterKey=='KubernetesVersion'].ParameterValue" --output text)
  [[ -z $v ]] && v=$(aws eks describe-cluster-versions --default-only --query 'clusterVersions[0].clusterVersion' --output text)
  echo "   Kubernetes $v, 약 15~20분(EKS → 애드온 → 노드그룹 → CoreDNS)"
  local ids; ids=$(cfg identities); [[ -n $ids ]] || die "Pod Identity를 쓰는 앱이 없음(app.yaml aws.serviceAccount)"
  role=$(cfg p cluster.deployRole)
  deploy $NAME-cluster cluster.yaml "$AWS_REGION" KubernetesVersion="$v" AppIdentities="$ids" \
    NodeInstanceTypes="$(cfg p cluster.nodeTypes)" NodeCapacity="$(cfg p cluster.capacity)" NetworkPolicy="$(cfg p cluster.networkPolicy)" NodeDesired="$(cfg p cluster.nodeDesired)" NodeMax="$(cfg p cluster.nodeMax)" \
    PlatformNodeInstanceTypes="$(cfg p cluster.platformNodes.types)" PlatformNodeDesired="$(cfg p cluster.platformNodes.desired)" \
    OperatorUserName="$(cfg p cluster.operator)" ${role:+DeployRoleName=$role}
}
step_kubeconfig() {
  aws eks update-kubeconfig --name $NAME >/dev/null
  kubectl wait --for=condition=Ready node --all --timeout=300s
  kubectl get nodes -o wide
}
step_argocd() { bash "$SVC/cluster/argocd/install.sh"; }
step_admin() {
  local a; for a in $(apps); do
    [[ $(cfg get "$a" admin) == true ]] || continue
    NAME=$NAME python3 "$OPS/admin-seed.py" "$a" "$(cfg get "$a" table)"
  done
}
step_verify() {   # 화면 있는 앱마다 https://<도메인>/api/health 200, 그리고 공유 ALB 직접 접속은 막혀야 함
  local a d i code h
  for a in $(apps); do
    d=$(cfg get "$a" web.domain); [[ -n $d ]] || continue
    echo "   [$a] ALB·DNS 기다림(최대 6분)"
    for i in $(seq 1 36); do code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://$d/api/health" || true); [[ $code == 200 ]] && break; sleep 10; done
    [[ $code == 200 ]] && echo "   ✅ [$a] https://$d/api/health 200" || die "[$a] /api/health $code(troubleshooting.md 2·3)"
  done
  h=$(kubectl get ingress -A -o jsonpath='{.items[0].status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
  [[ -n $h ]] || { echo "   Ingress 없음 → 직접 차단 확인 생략"; return; }
  if curl -sk --max-time 5 -o /dev/null "https://$h/api/health"; then die "ALB 직접 접속이 열려 있음(lab-D027, troubleshooting.md 13)"; fi
  echo "   ✅ ALB 직접 접속 막힘"
}

echo "app-bird-3 켜기"
run_steps \
  "check|켜기 전 점검(check-keep pre + 손으로 할 것, 빠지면 경고만)" \
  "backup|backup 스택: 백업 버킷(지우지 않음)" \
  "base|base 스택: VPC·역할·실행 템플릿(유지)" \
  "data|앱별 data 스택: 테이블·ECR(보존), 빈 테이블이면 백업에서 되살림" \
  "edge|앱별 edge 스택: CloudFront 인증서(us-east-1, 화면 있는 앱)" \
  "app|앱별 app 스택: 파드 역할·원본 인증서·S3·CloudFront·레코드" \
  "ready|클러스터 직전 최종 확인(빠지면 멈춤, 아무것도 안 만듦, 여기까지 비용 0)" \
  "cluster|직전 점검(빠지면 멈춤) → cluster 스택: EKS·노드·Pod Identity (여기부터 비용)" \
  "kubeconfig|kubectl 연결·노드 Ready" \
  "argocd|install.sh: ArgoCD → LBC·external-dns·앱(깃에서)" \
  "admin|관리자 자동 등록(aws.admin 앱, 테이블에 없을 때만, lab-D030)" \
  "verify|앱별 https://<도메인>/api/health, ALB 직접 차단 확인"
((list || dry)) || { echo; echo "끝. 끄기: bash services/app-bird-3/ops/down.sh"; }
