#!/usr/bin/env python3
"""app-bird-3 자원 전체 조회(lab-Q44 ⑫, lab-D036 d·e). 조회만, 비용 0. 계정 ID·인스턴스 ID는 가려서 출력(채팅에 붙여도 안전).
  python3 inventory.py                 목록(리전·서비스·종류·이름·소속) + 소속별 개수
  python3 inventory.py --save          목록을 ~/app-bird-3-inventory/<UTC 시각>.txt 에도 저장(지우기·켜기 앞뒤 비교용)
  python3 inventory.py --diff A B      저장한 두 목록 비교(없어진 것 −, 새로 생긴 것 +). B를 빼면 지금 상태와 비교
소속: 스택 이름(그 스택이 관리) / 손(ops/manual.yaml 항목) / ⚠ 스택 밖(남김 자원이 스택 없이 남음 등 → up.sh --orphan, down.sh --purge)
찾는 곳: 태그 Service=app-bird-3(서울·us-east-1) + 이름이 app-bird-3로 시작하는 IAM 역할·인스턴스 프로파일·S3 버킷·SSM 매개변수·로그 그룹."""
import datetime, pathlib, re, sys

NAME = "app-bird-3"
REGIONS = ["ap-northeast-2", "us-east-1"]
SAVE = pathlib.Path.home() / f"{NAME}-inventory"
# 손으로 만들거나 일부러 스크립트 밖에 둔 것(ops/manual.yaml과 같은 뜻)
MANUAL = {f"role/{NAME}-ci", f"parameter/{NAME}/argocd/deploy-key"}
MANUAL_RE = [re.compile(rf"^parameter/{NAME}/[^/]+/admin$"), re.compile(r"^hostedzone/"), re.compile(rf"^budget/{NAME}$")]


def mask(s):
    s = re.sub(r"(?<![0-9])[0-9]{12}(?![0-9])", "<ACCOUNT_ID>", str(s))
    return re.sub(r"\bi-0[0-9a-f]+", "i-…", s)


def short(arn):
    """ARN → (서비스, '종류/이름'). 계정 ID는 버림."""
    p = arn.split(":", 5)
    svc, res = p[2], p[5]
    if svc == "s3": res = "bucket/" + res
    if svc == "cloudformation": res = "/".join(res.split("/")[:2])   # stack/<이름>/<UUID> → stack/<이름>
    if svc == "acm": res = "certificate"   # 이름은 도메인으로 따로 채움
    return svc, res.replace(":", "/")


def collect():
    import boto3, botocore
    rows = {}   # (리전, 서비스, 종류/이름) → 물리 ID 후보 집합
    def add(region, svc, res, *phys):
        rows.setdefault((region, svc, res), set()).update(x for x in phys if x)
    for r in REGIONS:
        tg = boto3.client("resourcegroupstaggingapi", region_name=r)
        for page in tg.get_paginator("get_resources").paginate(TagFilters=[{"Key": "Service", "Values": [NAME]}]):
            for m in page["ResourceTagMappingList"]:
                arn = m["ResourceARN"]; svc, res = short(arn)
                if svc == "acm":
                    try: res = "certificate/" + boto3.client("acm", region_name=r).describe_certificate(CertificateArn=arn)["Certificate"]["DomainName"]
                    except botocore.exceptions.ClientError: res = "certificate/(지워짐)"
                add("global" if svc in ("s3", "iam", "cloudfront", "route53") else r, svc, res, arn, arn.rsplit("/", 1)[-1], arn.rsplit(":", 1)[-1], res.split("/", 1)[-1])
        logs = boto3.client("logs", region_name=r)
        for page in logs.get_paginator("describe_log_groups").paginate():
            for g in page["logGroups"]:
                if NAME in g["logGroupName"]: add(r, "logs", "log-group" + ("" if g["logGroupName"].startswith("/") else "/") + g["logGroupName"], g["logGroupName"])
        ssm = boto3.client("ssm", region_name=r)
        for page in ssm.get_paginator("describe_parameters").paginate(ParameterFilters=[{"Key": "Name", "Option": "BeginsWith", "Values": [f"/{NAME}/"]}]):
            for x in page["Parameters"]: add(r, "ssm", "parameter" + x["Name"], x["Name"])
    iam = boto3.client("iam")
    for page in iam.get_paginator("list_roles").paginate():
        for x in page["Roles"]:
            if x["RoleName"].startswith(NAME): add("global", "iam", "role/" + x["RoleName"], x["RoleName"], x["Arn"])
    for page in iam.get_paginator("list_instance_profiles").paginate():
        for x in page["InstanceProfiles"]:
            if any(rr["RoleName"].startswith(NAME) for rr in x["Roles"]) or x["InstanceProfileName"].startswith(NAME):
                add("global", "iam", "instance-profile/" + x["InstanceProfileName"], x["InstanceProfileName"])
    for b in boto3.client("s3").list_buckets()["Buckets"]:
        if b["Name"].startswith(NAME): add("global", "s3", "bucket/" + b["Name"], b["Name"])
    # 스택이 관리하는 것(물리 ID)
    owned = {}
    for r in REGIONS:
        cfn = boto3.client("cloudformation", region_name=r)
        for page in cfn.get_paginator("list_stacks").paginate(StackStatusFilter=[s for s in (
                "CREATE_COMPLETE", "UPDATE_COMPLETE", "UPDATE_ROLLBACK_COMPLETE", "IMPORT_COMPLETE", "IMPORT_ROLLBACK_COMPLETE",
                "ROLLBACK_COMPLETE", "CREATE_IN_PROGRESS", "UPDATE_IN_PROGRESS", "DELETE_FAILED", "REVIEW_IN_PROGRESS")]):
            for s in page["StackSummaries"]:
                if not s["StackName"].startswith(NAME): continue
                for x in cfn.describe_stack_resources(StackName=s["StackName"])["StackResources"]:
                    if x.get("PhysicalResourceId"): owned[x["PhysicalResourceId"]] = s["StackName"]
                owned[s["StackId"]] = s["StackName"]
    return rows, owned


def owner(key, phys, owned):
    res = key[2]
    if res in MANUAL or any(p.match(res) for p in MANUAL_RE): return "손"
    if key[1] == "cloudformation": return "스택 자체"
    for p in phys:
        if p in owned: return owned[p]
    if key[1] == "ec2" and res.startswith("fleet/"): return "EC2 Fleet 기록(Karpenter·노드그룹이 노드를 띄울 때 남김, 비용 0, 지울 것 없음)"
    if key[1] == "ssm" and res.endswith("/origin-verify"): return "up.sh 자동(비밀 헤더, 없으면 만듦)"
    if key[1] == "iam" and res.startswith("instance-profile/eks-"): return "EKS 노드그룹(클러스터와 함께 지워짐)"
    if key[1] == "eks" or (key[1] == "logs" and "/aws/eks/" in res): return "EKS(클러스터와 함께, 꺼져 있으면 태그 조회에 잠시 남은 기록)"
    return "⚠ 스택 밖"


def lines(rows, owned):
    return sorted(mask(f"{k[0]:15} {k[1]:15} {k[2]}  ← {owner(k, v, owned)}") for k, v in rows.items())


def diff(a, b):
    A, B = set(a), set(b)
    for x in sorted(A - B): print("  − " + x)
    for x in sorted(B - A): print("  + " + x)
    print(f"결과: 없어진 것 {len(A - B)}개, 새로 생긴 것 {len(B - A)}개, 같은 것 {len(A & B)}개")


def main(argv):
    if argv[:1] == ["--diff"]:
        if len(argv) < 2: print(__doc__); return 2
        a = pathlib.Path(argv[1]).read_text().splitlines()
        b = pathlib.Path(argv[2]).read_text().splitlines() if len(argv) > 2 else lines(*collect())
        diff(a, b); return 0
    L = lines(*collect())
    for x in L: print(x)
    by = {}
    for x in L: o = x.split("← ", 1)[1]; by[o] = by.get(o, 0) + 1
    print("\n소속별: " + ", ".join(f"{k} {v}" for k, v in sorted(by.items())))
    if "--save" in argv:
        SAVE.mkdir(exist_ok=True)
        f = SAVE / (datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ") + ".txt")
        f.write_text("\n".join(L) + "\n"); print(f"저장: {f}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
