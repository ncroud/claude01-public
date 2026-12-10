#!/usr/bin/env bash
# 클러스터 켜기 전·끄기 뒤 점검(조회만, 비용 0). infra/infrastructure.md 10-8 분류 기준.
#   bash check-keep.sh pre    # 켜기 전: 남아 있어야 할 것(A 무료 유지·B 보존)이 다 있나
#   bash check-keep.sh post   # 끄기 뒤: pre 항목 + 남을 위험(D)이 0개인가
# 앱별 항목은 app.yaml aws 블록에서 읽는다(앱이 늘어도 고칠 필요 없음).
# 하나라도 실패하면 끝에 목록을 보여 주고 종료 코드 1. 권한이 없어 못 본 항목은 "확인 불가"로 실패 처리.
# 비밀 값은 화면에 내지 않는다(CloudFront 헤더는 SSM 값과 같은지만 비교).
set -uo pipefail
mode=${1:?사용: bash check-keep.sh pre|post|cost}
[[ $mode == pre || $mode == post || $mode == cost ]] || { echo "사용: bash check-keep.sh pre|post|cost" >&2; exit 2; }   # cost = 남을 위험(D)만(down.sh --level app·data 뒤, 지운 스택의 A·B는 안 봄)

here="$(cd "$(dirname "$0")" && pwd)"
cfg() { python3 "$here/../config.py" "$@"; }   # 값: settings.yaml(공통) + cluster/apps/<앱>/app.yaml(앱)
_env=$(cfg env) && APPS=$(cfg apps) || { echo "값 파일 오류(python3 ops/config.py check)" >&2; exit 2; }
eval "$_env"; unset _env; R=$AWS_REGION
SSM_DK=$(cfg p secrets.deployKey)

fails=()
ok()   { printf '  ✅ %s\n' "$1"; }
bad()  { printf '  ❌ %s\n' "$1"; fails+=("$1"); }
# q <설명> <명령...>: 명령 결과(앞뒤 공백 제거)를 $out에 담는다. AWS 오류면 "확인 불가"로 실패.
q() { local d=$1; shift; if ! out=$("$@" 2>/tmp/check-keep.err); then bad "$d: 확인 불가($(head -c 120 /tmp/check-keep.err | tr '\n' ' '))"; return 1; fi; out=$(echo "$out" | xargs); }
has()  { local d=$1; shift; q "$d" "$@" || return; [[ -n $out && $out != None ]] && ok "$d" || bad "$d: 없음"; }
none() { local d=$1; shift; q "$d" "$@" || return; [[ -z $out || $out == None || $out == 0 ]] && ok "$d: 0개" || bad "$d: 남음 → $out"; }

if [[ $mode != cost ]]; then
echo "== A 무료 유지 =="
# base 스택이 아직 없으면(처음·백지) 켜기 전 점검에서는 base 자원을 실패로 세지 않음: up.sh base 단계가 만든다(남은 자원이 있으면 거기서 멈춤)
# (pipefail 때문에 aws 실패가 grep 결과를 덮지 않도록 출력을 먼저 받아 둔다)
missing() { local e; e=$(aws cloudformation describe-stacks --region $R --stack-name "$1" 2>&1 >/dev/null); [[ $e == *"does not exist"* ]]; }
nobase=0; [[ $mode == pre ]] && missing $NAME-base && nobase=1
((nobase)) && printf '  ➕ %s\n' "base 스택 없음(VPC·서브넷·역할 7개·Loki 버킷·실행 템플릿) → up.sh base 단계가 만듦"
base_roles="eks-cluster eks-node lbc external-dns loki grafana karpenter"; ((nobase)) && base_roles=""
for r in $base_roles $APPS; do   # ci 역할은 클러스터와 상관없어 ops/manual.yaml에서 알림만
  has "IAM 역할 $NAME-$r" aws iam get-role --role-name "$NAME-$r" --query Role.RoleName --output text
done
# 백업 스택이 아직 없으면(처음 켤 때) 켜기 전 점검에서는 실패가 아님: up.sh backup 단계가 바로 만든다
if [[ $mode == pre ]] && missing $NAME-backup; then
  printf '  ➕ %s\n' "S3 백업 버킷(app-bird-3-backup 스택): 아직 없음 → up.sh backup 단계가 만듦"
else
has "S3 백업 버킷(app-bird-3-backup 스택)" aws cloudformation describe-stacks --region $R --stack-name $NAME-backup --query "Stacks[0].Outputs[?OutputKey=='BackupBucketName'].OutputValue" --output text
fi
if ((nobase == 0)); then
LOKI_BUCKET=$(aws cloudformation describe-stacks --region $R --stack-name $NAME-base --query "Stacks[0].Outputs[?OutputKey=='LokiBucketName'].OutputValue" --output text 2>/dev/null)
has "S3 로그 버킷(Loki)" aws s3api get-bucket-location --bucket "${LOKI_BUCKET:-none}" --query LocationConstraint --output text
# 값 일치(lab-D032): Git loki/values.yaml의 버킷 이름(손으로 씀)이 base 스택이 만든 버킷과 같은가. 다르면 로그가 저장되지 않는다
GIT_BUCKETS=$(python3 -c 'import sys,yaml; b=yaml.safe_load(open(sys.argv[1]))["loki"]["storage"]["bucketNames"]; print(" ".join(sorted(set(b.values()))))' "$here/../../cluster/platform/loki/values.yaml" 2>/dev/null)
[[ -n $LOKI_BUCKET && $GIT_BUCKETS == "$LOKI_BUCKET" ]] && ok "Loki 버킷 이름 Git = base 스택" || bad "Loki 버킷 이름: Git loki/values.yaml($GIT_BUCKETS) ≠ base 스택(${LOKI_BUCKET:-없음})"
has "VPC $NAME" aws ec2 describe-vpcs --region $R --filters Name=tag:Name,Values=$NAME --query 'Vpcs[].VpcId' --output text
q "ELB 태그 서브넷" aws ec2 describe-subnets --region $R --filters Name=tag:kubernetes.io/role/elb,Values=1 Name=tag:Service,Values=$NAME --query 'length(Subnets)' --output text \
  && { [[ $out -ge 2 ]] && ok "ELB 태그 서브넷 ${out}개" || bad "ELB 태그 서브넷: ${out}개(2개 필요)"; }
has "실행 템플릿 $NAME-node" aws ec2 describe-launch-templates --region $R --launch-template-names $NAME-node --query 'LaunchTemplates[].LaunchTemplateName' --output text
fi
for p in "$SSM_DK" $(cfg secrets | cut -d" " -f2); do
  has "SSM $p" aws ssm get-parameter --region $R --name "$p" --query Parameter.Type --output text
done

echo "== B 보존 · 앱별 유지 =="
for APP in $APPS; do
  echo "-- 앱 $APP"
  SSM_OV=$(cfg get $APP web.originVerifyParam); TABLE=$(cfg get $APP table); DOMAIN=$(cfg get $APP web.domain); ORIGIN=$(cfg get $APP web.originDomain)
  TAG=$(grep -A1 "name: $NAME/$APP\$" "$here/../../cluster/apps/$APP/base/kustomization.yaml" 2>/dev/null | sed -n 's/.*newTag: "\(.*\)"/\1/p')
  if [[ -n $TABLE ]]; then
    q "DynamoDB $TABLE" aws dynamodb describe-table --region $R --table-name $TABLE --query '[Table.TableStatus,Table.DeletionProtectionEnabled]' --output text \
      && { [[ $out == "ACTIVE True" ]] && ok "DynamoDB $TABLE(활성, 삭제 방지)" || bad "DynamoDB $TABLE: 상태 $out(ACTIVE True 기대)"; }
  fi
  if [[ -n $TAG ]]; then
    has "ECR $NAME/$APP:$TAG" aws ecr describe-images --region $R --repository-name $NAME/$APP --image-ids imageTag="$TAG" --query 'imageDetails[].imageTags[0]' --output text
  else
    has "ECR $NAME/$APP" aws ecr describe-repositories --region $R --repository-names $NAME/$APP --query 'repositories[].repositoryName' --output text
  fi
  [[ -n $DOMAIN ]] || continue
  has "서울 인증서 $ORIGIN(발급됨)" aws acm list-certificates --region $R --certificate-statuses ISSUED --query "CertificateSummaryList[?DomainName=='$ORIGIN'].DomainName" --output text
  has "$EDGE_REGION 인증서 $DOMAIN(발급됨)" aws acm list-certificates --region $EDGE_REGION --certificate-statuses ISSUED --query "CertificateSummaryList[?DomainName=='$DOMAIN'].DomainName" --output text
  dist=$(aws cloudfront list-distributions --query "DistributionList.Items[?Aliases.Items[0]=='$DOMAIN'].Id" --output text 2>/dev/null)
  if [[ $dist =~ ^E[A-Z0-9]+$ ]]; then
    ok "CloudFront $DOMAIN"
    want=$(aws ssm get-parameter --region $R --name "$SSM_OV" --with-decryption --query Parameter.Value --output text 2>/dev/null)
    got=$(aws cloudfront get-distribution-config --id "$dist" --query "DistributionConfig.Origins.Items[?DomainName=='$ORIGIN'] | [0].CustomHeaders.Items[?HeaderName=='X-Origin-Verify'] | [0].HeaderValue" --output text 2>/dev/null)
    [[ -n $want && $got == "$want" ]] && ok "CloudFront 비밀 헤더 = SSM 값" || bad "[$APP] CloudFront 비밀 헤더: 없거나 SSM 값과 다름(runbook 4-6 C)"
    unset want got
  else
    bad "CloudFront $DOMAIN: 없음 또는 확인 불가"
  fi
done
fi

if [[ $mode == post || $mode == cost ]]; then
  echo "== D 남을 위험(0개여야 함) =="
  none "EKS 클러스터 $NAME" aws eks list-clusters --region $R --query "clusters[?@=='$NAME']" --output text
  none "실행 중 EC2(Service=$NAME)" aws ec2 describe-instances --region $R --filters Name=tag:Service,Values=$NAME Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output text
  none "실행 중 EC2(eks:cluster-name=$NAME)" aws ec2 describe-instances --region $R --filters Name=tag:eks:cluster-name,Values=$NAME Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output text
  none "Karpenter EC2" aws ec2 describe-instances --region $R --filters Name=tag:karpenter.sh/discovery,Values=$NAME Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output text
  none "Karpenter 인스턴스 프로파일(IAM)" aws iam list-instance-profiles --path-prefix /karpenter/ --query "InstanceProfiles[?contains(Path,'/$NAME/')].InstanceProfileName" --output text
  q "ALB" aws elbv2 describe-load-balancers --region $R --query 'LoadBalancers[].LoadBalancerArn' --output text && {
    left=""; for a in $out; do
      t=$(aws elbv2 describe-tags --region $R --resource-arns "$a" --query "TagDescriptions[].Tags[?Key=='Service'||Key=='elbv2.k8s.aws/cluster'].Value" --output text 2>/dev/null)
      [[ $t == *$NAME* ]] && left+=" ${a##*:loadbalancer/}"
    done; [[ -z $left ]] && ok "ALB($NAME): 0개" || bad "ALB($NAME): 남음 →$left"; }
  none "LBC 보안 그룹" aws ec2 describe-security-groups --region $R --filters Name=tag:elbv2.k8s.aws/cluster,Values=$NAME --query 'SecurityGroups[].GroupId' --output text
  none "남은 EBS(클러스터 태그)" aws ec2 describe-volumes --region $R --filters Name=tag-key,Values=kubernetes.io/cluster/$NAME --query 'Volumes[].VolumeId' --output text
  none "연결 안 된 탄력적 IP" aws ec2 describe-addresses --region $R --query 'Addresses[?AssociationId==null].PublicIp' --output text
  for APP in $APPS; do
    ORIGIN=$(cfg get $APP web.originDomain); ZONE=$(cfg get $APP web.hostedZoneId); [[ -n $ORIGIN ]] || continue
    none "DNS 레코드 $ORIGIN" aws route53 list-resource-record-sets --hosted-zone-id $ZONE --query "ResourceRecordSets[?Name=='$ORIGIN.'].Type" --output text
  done
  q "EKS 로그 그룹" aws logs describe-log-groups --region $R --log-group-name-prefix /aws/eks/$NAME --query 'logGroups[].[logGroupName,retentionInDays]' --output text \
    && { [[ -z $out || $out != *None* ]] && ok "EKS 로그 그룹: 없거나 보존 기간 있음" || bad "EKS 로그 그룹: 보존 기간 없음(영구 과금) → $out"; }
fi

rm -f /tmp/check-keep.err
echo
if ((${#fails[@]})); then echo "결과: 실패 ${#fails[@]}개"; printf ' - %s\n' "${fails[@]}"; exit 1; fi
echo "결과: 모두 통과($mode)"
