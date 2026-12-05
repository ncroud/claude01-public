#!/usr/bin/env bash
# lab-Q07 A안(한 번만): 손으로 만든 base 자원(무료)을 지운다 → 그 뒤 up.sh --only base가 스택으로 새로 만든다. 끝나면 이 파일은 지운다(tmp-).
#   bash tmp-q07-delete-manual-base.sh           # 미리보기: 지울 대상만 보여 줌(아무것도 바꾸지 않음)
#   bash tmp-q07-delete-manual-base.sh --apply   # 확인(yes 입력) 뒤 삭제
# 지우는 것: VPC app-bird-3(엔드포인트·서브넷·라우팅 테이블·IGW·보안 그룹 포함), IAM 역할 eks-cluster·eks-node·lbc·external-dns, 실행 템플릿 app-bird-3-node
# 지우지 않는 것: 역할 app-bird-3-lab(app 스택이 가져옴)·app-bird-3-ci(손 관리), 테이블·ECR·S3·CloudFront·인증서·SSM
set -uo pipefail
R=ap-northeast-2; NAME=app-bird-3; apply=0; [[ ${1:-} == --apply ]] && apply=1
a() { aws --region $R "$@"; }
die() { echo "중단: $*" >&2; exit 1; }

[[ -z $(a eks list-clusters --query "clusters[?@=='$NAME']" --output text) ]] || die "EKS 클러스터 $NAME가 있음(down.sh 먼저)"
a cloudformation describe-stacks --stack-name $NAME-base >/dev/null 2>&1 && die "base 스택이 이미 있음(이 스크립트는 필요 없음)"
vpc=$(a ec2 describe-vpcs --filters Name=tag:Name,Values=$NAME --query 'Vpcs[].VpcId' --output text)
[[ $vpc =~ ^vpc-[0-9a-f]+$ ]] || die "VPC $NAME가 하나가 아님: '$vpc'"
eni=$(a ec2 describe-network-interfaces --filters Name=vpc-id,Values=$vpc --query 'NetworkInterfaces[].[NetworkInterfaceId,Description]' --output text)
[[ -z $eni ]] || die "VPC 안에 네트워크 인터페이스가 남아 있음(ALB·노드 등): $eni"
ep=$(a ec2 describe-vpc-endpoints --filters Name=vpc-id,Values=$vpc --query 'VpcEndpoints[].VpcEndpointId' --output text)
sn=$(a ec2 describe-subnets --filters Name=vpc-id,Values=$vpc --query 'Subnets[].SubnetId' --output text)
rt=$(a ec2 describe-route-tables --filters Name=vpc-id,Values=$vpc --query 'RouteTables[?!(Associations[?Main])].RouteTableId' --output text)
igw=$(a ec2 describe-internet-gateways --filters Name=attachment.vpc-id,Values=$vpc --query 'InternetGateways[].InternetGatewayId' --output text)
sg=$(a ec2 describe-security-groups --filters Name=vpc-id,Values=$vpc --query "SecurityGroups[?GroupName!='default'].GroupId" --output text)
roles=(); for r in eks-cluster eks-node lbc external-dns; do aws iam get-role --role-name $NAME-$r >/dev/null 2>&1 && roles+=($NAME-$r); done
lt=$(a ec2 describe-launch-templates --filters Name=launch-template-name,Values=$NAME-node --query 'LaunchTemplates[].LaunchTemplateId' --output text 2>/dev/null)

echo "== 지울 대상 =="
echo "  VPC            $vpc"
echo "  엔드포인트     ${ep:-없음}"
echo "  서브넷         ${sn:-없음}"
a ec2 describe-subnets --subnet-ids $sn --query 'Subnets[].[Tags[?Key==`Name`]|[0].Value,CidrBlock]' --output text 2>/dev/null | sed 's/^/                 (기록) /'
echo "  라우팅 테이블  ${rt:-없음}(기본 테이블은 VPC와 함께)"
echo "  IGW            ${igw:-없음}"
echo "  보안 그룹      ${sg:-없음}(default 제외)"
echo "  IAM 역할       ${roles[*]:-없음}"
echo "  실행 템플릿    ${lt:-없음}"
((apply)) || { echo; echo "미리보기만. 삭제: 같은 명령 끝에 --apply"; exit 0; }

read -r -p $'\n위 자원을 지웁니다(무료 자원, 다음 단계에서 스택으로 다시 만듦). 진행하려면 yes: ' ok
[[ $ok == yes ]] || die "취소"
set -e
[[ -n $ep ]] && { a ec2 delete-vpc-endpoints --vpc-endpoint-ids $ep >/dev/null; echo "  엔드포인트 삭제 요청"; \
  for i in $(seq 1 30); do [[ -z $(a ec2 describe-vpc-endpoints --filters Name=vpc-id,Values=$vpc Name=vpc-endpoint-state,Values=available,deleting --query 'VpcEndpoints[].VpcEndpointId' --output text) ]] && break; sleep 5; done; }
for s in $sn; do a ec2 delete-subnet --subnet-id $s; echo "  서브넷 $s 삭제"; done
for t in $rt; do a ec2 delete-route-table --route-table-id $t; echo "  라우팅 테이블 $t 삭제"; done
for g in $igw; do a ec2 detach-internet-gateway --internet-gateway-id $g --vpc-id $vpc; a ec2 delete-internet-gateway --internet-gateway-id $g; echo "  IGW $g 삭제"; done
for g in $sg; do a ec2 delete-security-group --group-id $g; echo "  보안 그룹 $g 삭제"; done
a ec2 delete-vpc --vpc-id $vpc; echo "  VPC $vpc 삭제"
for r in "${roles[@]}"; do
  for p in $(aws iam list-attached-role-policies --role-name $r --query 'AttachedPolicies[].PolicyArn' --output text); do aws iam detach-role-policy --role-name $r --policy-arn $p; done
  for p in $(aws iam list-role-policies --role-name $r --query 'PolicyNames' --output text); do aws iam delete-role-policy --role-name $r --policy-name $p; done
  for ip in $(aws iam list-instance-profiles-for-role --role-name $r --query 'InstanceProfiles[].InstanceProfileName' --output text); do
    aws iam remove-role-from-instance-profile --instance-profile-name $ip --role-name $r; aws iam delete-instance-profile --instance-profile-name $ip; done
  aws iam delete-role --role-name $r; echo "  역할 $r 삭제"
done
[[ -n $lt ]] && { a ec2 delete-launch-template --launch-template-id $lt >/dev/null; echo "  실행 템플릿 $lt 삭제"; }
echo; echo "✅ 끝. 다음: bash services/app-bird-3/ops/up.sh --only base"
