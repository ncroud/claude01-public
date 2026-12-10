#!/usr/bin/env python3
"""스택 없이 남은 자원(남김 Retain 설정이라 스택을 지워도 남은 것) 찾기·가져오기(lab-Q44 ③, lab-D036 a·b).
  python3 orphan.py find   <스택> <템플릿> <리전> [K=V ...]   남은 자원 목록. 있으면 종료 코드 3, 없으면 0
  python3 orphan.py import <스택> <템플릿> <리전> [K=V ...]   남은 자원만 담은 템플릿으로 IMPORT 변경 세트 → 실행
up.sh가 스택이 없을 때만 부른다(--orphan stop: find 후 멈춤 / --orphan import: import 후 이어서 일반 배포가 나머지를 만듦).
K=V는 그 스택의 배포 매개변수(up.sh가 deploy에 넘기는 것과 같음). 비밀 값은 출력하지 않는다.
이어 붙이는 자원(게이트웨이 연결·경로·서브넷 연결·VPC 엔드포인트)은 가져오지 않고 떼어 낸 뒤 일반 배포가 다시 만든다(클러스터가 없을 때만, 비용 0).
ACM 인증서는 CloudFormation 가져오기를 지원하지 않아 건너뜀(새로 발급, 옛 인증서는 남음: 비용 0, 손으로 지워도 됨)."""
import json, pathlib, re, sys, time

import boto3, botocore, yaml

CFN = pathlib.Path(__file__).resolve().parent.parent / "aws" / "cfn"
GLUE = {"AWS::EC2::VPCGatewayAttachment", "AWS::EC2::Route", "AWS::EC2::SubnetRouteTableAssociation", "AWS::EC2::VPCEndpoint"}
SKIP = {"AWS::CertificateManager::Certificate"}
KEY = {"AWS::S3::Bucket": "BucketName", "AWS::IAM::Role": "RoleName", "AWS::DynamoDB::Table": "TableName",
       "AWS::ECR::Repository": "RepositoryName", "AWS::EC2::VPC": "VpcId", "AWS::EC2::InternetGateway": "InternetGatewayId",
       "AWS::EC2::RouteTable": "RouteTableId", "AWS::EC2::Subnet": "SubnetId", "AWS::EC2::LaunchTemplate": "LaunchTemplateId"}


def mask(s):
    s = re.sub(r"(?<![0-9])[0-9]{12}(?![0-9])", "<ACCOUNT_ID>", str(s))
    return re.sub(r"\bi-0[0-9a-f]+", "i-…", s)


def say(*a):
    print(*(mask(x) for x in a))


class CfnLoader(yaml.SafeLoader):
    pass


def _tag(loader, suffix, node):
    if isinstance(node, yaml.ScalarNode): v = loader.construct_scalar(node)
    elif isinstance(node, yaml.SequenceNode): v = loader.construct_sequence(node, deep=True)
    else: v = loader.construct_mapping(node, deep=True)
    if suffix == "Ref": return {"Ref": v}
    if suffix == "Condition": return {"Condition": v}
    if suffix == "GetAtt" and isinstance(v, str): v = v.split(".", 1)
    return {f"Fn::{suffix}": v}


CfnLoader.add_multi_constructor("!", _tag)


def load(tpl):
    return yaml.load((CFN / tpl).read_text(), Loader=CfnLoader)


def ev(x, p, region):
    """이름 값 계산(매개변수 Ref·Sub만). 못 하면 None."""
    pseudo = {"AWS::Region": region}
    if isinstance(x, str): return x
    if isinstance(x, dict) and "Ref" in x: return p.get(x["Ref"], pseudo.get(x["Ref"]))
    if isinstance(x, dict) and "Fn::Sub" in x and isinstance(x["Fn::Sub"], str):
        out = x["Fn::Sub"]
        for k in re.findall(r"\$\{([^}]+)\}", out):
            v = p.get(k, pseudo.get(k))
            if v is None: return None
            out = out.replace("${" + k + "}", v)
        return out
    return None


def tag_name(props, p, region):
    for t in props.get("Tags") or []:
        if isinstance(t, dict) and t.get("Key") == "Name": return ev(t.get("Value"), p, region)
    return None


def refs(x):
    """자원이 가리키는 논리 ID(Ref·GetAtt·Sub 안)."""
    out = set()
    if isinstance(x, dict):
        for k, v in x.items():
            if k == "Ref" and isinstance(v, str): out.add(v)
            elif k == "Fn::GetAtt": out.add(v[0] if isinstance(v, list) else str(v).split(".")[0])
            elif k == "Fn::Sub":
                s = v if isinstance(v, str) else v[0]
                out |= {m.split(".")[0] for m in re.findall(r"\$\{([^}!]+)\}", s)}
                if not isinstance(v, str): out |= refs(v[1])
            else: out |= refs(v)
    elif isinstance(x, list):
        for v in x: out |= refs(v)
    return out


class Aws:
    """실제 조회. 시험에서는 같은 이름의 메서드를 가진 가짜로 바꾼다."""
    def __init__(self, region):
        self.r = region
        self.ec2 = boto3.client("ec2", region_name=region)

    def one(self, items, idk, what):
        if len(items) > 1: sys.exit(mask(f"중단: {what} 가 {len(items)}개(이름 겹침) → 손으로 정리 뒤 다시"))
        return items[0][idk] if items else None

    def find(self, typ, name):
        f = [{"Name": "tag:Name", "Values": [name]}]
        try:
            if typ == "AWS::EC2::VPC": return self.one(self.ec2.describe_vpcs(Filters=f)["Vpcs"], "VpcId", f"VPC {name}")
            if typ == "AWS::EC2::InternetGateway": return self.one(self.ec2.describe_internet_gateways(Filters=f)["InternetGateways"], "InternetGatewayId", f"인터넷 게이트웨이 {name}")
            if typ == "AWS::EC2::RouteTable": return self.one(self.ec2.describe_route_tables(Filters=f)["RouteTables"], "RouteTableId", f"라우팅 테이블 {name}")
            if typ == "AWS::EC2::Subnet": return self.one(self.ec2.describe_subnets(Filters=f)["Subnets"], "SubnetId", f"서브넷 {name}")
            if typ == "AWS::EC2::LaunchTemplate":
                return self.ec2.describe_launch_templates(LaunchTemplateNames=[name])["LaunchTemplates"][0]["LaunchTemplateId"]
            if typ == "AWS::IAM::Role": boto3.client("iam").get_role(RoleName=name); return name
            if typ == "AWS::S3::Bucket": boto3.client("s3").head_bucket(Bucket=name); return name
            if typ == "AWS::DynamoDB::Table": boto3.client("dynamodb", region_name=self.r).describe_table(TableName=name); return name
            if typ == "AWS::ECR::Repository": boto3.client("ecr", region_name=self.r).describe_repositories(repositoryNames=[name]); return name
        except botocore.exceptions.ClientError as e:
            c = e.response["Error"]["Code"]
            if c in ("403", "AccessDenied") and typ == "AWS::S3::Bucket":
                sys.exit(f"중단: 버킷 이름 {name} 을 다른 계정이 씀 → settings 이름 바꾸기")
            return None
        return None


def scan(tpl, p, region, aws):
    """(가져올 [(논리 ID, 유형, 키, 값, 보이는 이름)], 건너뛴 [(논리 ID, 이유)])"""
    t = load(tpl)
    found, skipped = [], []
    for lid, r in t["Resources"].items():
        if r.get("DeletionPolicy") != "Retain": continue
        typ, props = r["Type"], r.get("Properties") or {}
        if typ in GLUE: continue
        if typ in SKIP: skipped.append((lid, "인증서는 가져오기 안 됨 → 새로 발급(옛 것은 남음)")); continue
        if typ not in KEY: skipped.append((lid, f"{typ} 가져오기 미지원 → 손으로 확인")); continue
        name = tag_name(props, p, region) if typ.startswith("AWS::EC2::") and typ != "AWS::EC2::LaunchTemplate" else \
            ev(props.get({"AWS::EC2::LaunchTemplate": "LaunchTemplateName"}.get(typ, KEY[typ])), p, region)
        if not name: continue   # 이름 없음(조건으로 안 만드는 자원 등)
        v = aws.find(typ, name)
        if v: found.append((lid, typ, KEY[typ], v, name))
    return t, found, skipped


def subset(t, found):
    keep = {f[0] for f in found}
    res = {k: v for k, v in t["Resources"].items() if k in keep}
    bad = {k: sorted(refs(v) & (set(t["Resources"]) - keep)) for k, v in res.items()}
    bad = {k: v for k, v in bad.items() if v}
    if bad: sys.exit("중단: 가져올 자원이 가져오지 않는 자원을 가리킴 " + json.dumps(bad, ensure_ascii=False) + " → 손으로 정리")
    out = {k: v for k, v in t.items() if k not in ("Outputs", "Resources")}
    out["Resources"] = res
    return out


def unglue(region, found):
    """VPC를 가져올 때: 이어 붙인 것을 떼어 낸다(일반 배포가 다시 만듦). 클러스터가 없어 트래픽 없음."""
    ids = {f[1]: f[3] for f in found}
    v = ids.get("AWS::EC2::VPC")
    if not v: return
    ec2 = boto3.client("ec2", region_name=region)
    for g in ec2.describe_internet_gateways(Filters=[{"Name": "attachment.vpc-id", "Values": [v]}])["InternetGateways"]:
        ec2.detach_internet_gateway(InternetGatewayId=g["InternetGatewayId"], VpcId=v); say(f"   떼어 냄: 인터넷 게이트웨이 연결")
    e = [x["VpcEndpointId"] for x in ec2.describe_vpc_endpoints(Filters=[{"Name": "vpc-id", "Values": [v]}])["VpcEndpoints"] if x["State"].lower() not in ("deleted", "deleting")]
    if e:
        ec2.delete_vpc_endpoints(VpcEndpointIds=e); say(f"   지움: VPC 엔드포인트 {len(e)}개(일반 배포가 다시 만듦)")
        for _ in range(30):
            if not [x for x in ec2.describe_vpc_endpoints(Filters=[{"Name": "vpc-id", "Values": [v]}])["VpcEndpoints"] if x["State"].lower() not in ("deleted",)]: break
            time.sleep(5)
    for rt in ec2.describe_route_tables(Filters=[{"Name": "vpc-id", "Values": [v]}])["RouteTables"]:
        for a in rt.get("Associations", []):
            if not a.get("Main"): ec2.disassociate_route_table(AssociationId=a["RouteTableAssociationId"])
        for r in rt.get("Routes", []):
            if r.get("DestinationCidrBlock") == "0.0.0.0/0" and r.get("GatewayId", "").startswith("igw-"):
                ec2.delete_route(RouteTableId=rt["RouteTableId"], DestinationCidrBlock="0.0.0.0/0")
    say("   떼어 냄: 서브넷 연결·기본 경로(일반 배포가 다시 만듦)")


def main(argv):
    if len(argv) < 4 or argv[0] not in ("find", "import"): print(__doc__); return 2
    cmd, stack, tpl, region = argv[:4]
    p = dict(a.split("=", 1) for a in argv[4:])
    t, found, skipped = scan(tpl, p, region, Aws(region))
    if not found: return 0
    for lid, why in skipped: say(f"   ⚪ {lid}: {why}")
    say(f"   스택 {stack} 없음, 남은 자원 {len(found)}개:")
    for lid, typ, key, v, name in found: say(f"      - {lid:20} {typ:28} {name}")
    if cmd == "find": return 3
    if boto3.client("eks", region_name=region).list_clusters().get("clusters") and any(f[1] == "AWS::EC2::VPC" for f in found):
        sys.exit("중단: 클러스터가 있어 VPC를 떼어 내지 않음")
    body = subset(t, found)
    unglue(region, found)
    cfn = boto3.client("cloudformation", region_name=region)
    cs = f"orphan-import-{int(time.time())}"
    tp = set(body.get("Parameters", {}))
    cfn.create_change_set(
        StackName=stack, ChangeSetName=cs, ChangeSetType="IMPORT", TemplateBody=json.dumps(body),
        Capabilities=["CAPABILITY_NAMED_IAM"],
        Parameters=[{"ParameterKey": k, "ParameterValue": v} for k, v in p.items() if k in tp],
        ResourcesToImport=[{"ResourceType": typ, "LogicalResourceId": lid, "ResourceIdentifier": {key: v}} for lid, typ, key, v, _ in found])
    try:
        cfn.get_waiter("change_set_create_complete").wait(StackName=stack, ChangeSetName=cs)
    except botocore.exceptions.WaiterError:
        d = cfn.describe_change_set(StackName=stack, ChangeSetName=cs)
        sys.exit(mask(f"중단: 가져오기 변경 세트 실패 → {d.get('StatusReason')}\n   정리: aws cloudformation delete-stack --region {region} --stack-name {stack} (빈 REVIEW_IN_PROGRESS 스택)"))
    cfn.execute_change_set(StackName=stack, ChangeSetName=cs)
    cfn.get_waiter("stack_import_complete").wait(StackName=stack, WaiterConfig={"Delay": 10, "MaxAttempts": 90})
    say(f"   ✅ {stack}: 남은 자원 {len(found)}개를 가져옴(자원은 그대로) → 이어서 일반 배포가 나머지를 만듦")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
