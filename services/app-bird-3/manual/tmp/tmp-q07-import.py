#!/usr/bin/env python3
"""lab-Q07 A안(한 번만): 손으로 만든 자원을 CloudFormation 스택으로 가져온다(import). 끝나면 이 파일은 지운다(tmp-).
  python3 tmp-q07-import.py data <앱>           # 미리보기: 가져올 자원과 실제 ID(AWS에 쓰지 않음)
  python3 tmp-q07-import.py data <앱> --apply   # 변경 세트 IMPORT 생성 → 내용 확인 → y면 실행
  python3 tmp-q07-import.py app  <앱> [--apply]
가져오기를 지원하지 않는 ACM 인증서·Route 53 레코드는 여기서 빼고, 다음 up.sh 단계가 새로 만든다.
비밀 값(OriginVerify)은 SSM에서 읽어 넘기기만 하고 출력하지 않는다."""
import builtins, json, pathlib, re, subprocess, sys, time
import boto3, yaml

HERE = pathlib.Path(__file__).resolve().parent
SVC = HERE.parent.parent
sys.path.insert(0, str(SVC / "ops"))
import config  # noqa: E402  (settings.yaml + app.yaml)

_print = builtins.print
def print(*a, **k):   # 화면 출력에서 계정 ID(12자리)를 <ACCOUNT_ID>로 가린다(채팅에 붙여도 안전)
    _print(*(re.sub(r"(?<![0-9])[0-9]{12}(?![0-9])", "<ACCOUNT_ID>", str(x)) for x in a), **k)


KEEP = {  # 스택 종류 → 가져올 논리 ID
    "data": ["Table", "Repository"],
    "app": ["PodRole", "FrontendBucket", "FrontendBucketPolicy", "Oac", "ApiCachePolicy", "OriginRequestPolicy", "SpaFunction", "Distribution"],
}
TPL = {"data": "app-data.yaml", "app": "app.yaml"}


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


def ids(stack: str, app: str, a: dict, pf: dict) -> tuple:
    """논리 ID → (자원 유형, 식별자 키, 값), 그리고 추가 매개변수."""
    w, web = a["aws"], a["aws"].get("web") or {}
    R = pf["region"]
    extra = {}
    if stack == "data":
        m = {"Repository": ("AWS::ECR::Repository", "RepositoryName", f"{pf['name']}/{app}")}
        if w.get("table"): m["Table"] = ("AWS::DynamoDB::Table", "TableName", w["table"])
        return m, extra
    cf = boto3.client("cloudfront")
    dist = None
    for page in cf.get_paginator("list_distributions").paginate():
        for d in (page.get("DistributionList") or {}).get("Items", []):
            if web["domain"] in (d.get("Aliases") or {}).get("Items", []): dist = d
    if not dist: sys.exit(f"중단: {web['domain']} CloudFront 배포를 못 찾음")
    cfg = cf.get_distribution_config(Id=dist["Id"])["DistributionConfig"]
    s3 = [o for o in cfg["Origins"]["Items"] if o.get("OriginAccessControlId")]
    beh = [b for b in (cfg.get("CacheBehaviors") or {}).get("Items", []) if b["PathPattern"].startswith("/api")]
    fa = (cfg["DefaultCacheBehavior"].get("FunctionAssociations") or {}).get("Items", [])
    managed = {"4135ea2d-6df8-44a3-9df3-4b5a84be39ad", "658327ea-f89d-4fab-a63d-7e88639e58f6"}
    api_cp = [b["CachePolicyId"] for b in beh if b["CachePolicyId"] not in managed]
    orp = {b.get("OriginRequestPolicyId") for b in beh} - {None}
    if len(s3) != 1 or not api_cp or len(orp) != 1 or len(fa) != 1:
        sys.exit(f"중단: 배포 구성이 예상과 다름(S3 원본 {len(s3)}, /api 캐시 정책 {api_cp}, 원본 요청 정책 {orp}, 함수 {len(fa)}) → 손으로 확인")
    m = {
        "PodRole": ("AWS::IAM::Role", "RoleName", f"{pf['name']}-{app}"),
        "FrontendBucket": ("AWS::S3::Bucket", "BucketName", web["frontendBucket"]),
        "FrontendBucketPolicy": ("AWS::S3::BucketPolicy", "Bucket", web["frontendBucket"]),
        "Oac": ("AWS::CloudFront::OriginAccessControl", "Id", s3[0]["OriginAccessControlId"]),
        "ApiCachePolicy": ("AWS::CloudFront::CachePolicy", "Id", api_cp[0]),
        "OriginRequestPolicy": ("AWS::CloudFront::OriginRequestPolicy", "Id", orp.pop()),
        "SpaFunction": ("AWS::CloudFront::Function", "FunctionARN", fa[0]["FunctionARN"]),
        "Distribution": ("AWS::CloudFront::Distribution", "Id", dist["Id"]),
    }
    extra["EdgeCertificateArn"] = cfg["ViewerCertificate"]["ACMCertificateArn"]   # 지금 쓰는 손 인증서(다음 app 단계가 새 것으로 바꿈)
    return m, extra


def main(argv):
    if len(argv) < 2 or argv[0] not in KEEP: print(__doc__); return 2
    stack, app, apply = argv[0], argv[1], "--apply" in argv
    pf = config.platform(); apps = config.load(pf)
    if config.errors(pf, apps): sys.exit("중단: python3 services/app-bird-3/ops/config.py check")
    a = apps[app]
    name = f"{pf['name']}-app-{app}" + ("-data" if stack == "data" else "")
    m, extra = ids(stack, app, a, pf)

    t = yaml.load((SVC / "aws" / "cfn" / TPL[stack]).read_text(), Loader=CfnLoader)
    t["Resources"] = {k: v for k, v in t["Resources"].items() if k in m}
    t.pop("Outputs", None)   # 출력은 다음 up.sh 단계(일반 배포)가 더한다
    if "SpaFunction" in t["Resources"]:   # 함수는 이름으로 찾아 가져온다 → 손으로 만든 실제 이름을 넣는다(새 이름으로 바꾸는 것은 다음 up.sh)
        t["Resources"]["SpaFunction"]["Properties"]["Name"] = m["SpaFunction"][2].rsplit("/", 1)[1]
    for r in t["Resources"].values():   # 가져오기는 모든 자원에 DeletionPolicy가 있어야 한다(지우지 않게 Retain)
        r.setdefault("DeletionPolicy", "Retain")
    params = dict(p.split("=", 1) for p in config.params(app, a, stack))
    params.update(extra)
    params = {k: v for k, v in params.items() if k in t.get("Parameters", {})}

    print(f"== 스택 {name} 가져오기({pf['region']}) ==")
    for k, (typ, key, val) in m.items(): print(f"  {k:22} {typ:40} {key}={val}")
    print("  매개변수:", ", ".join(f"{k}={v}" for k, v in params.items()))
    if not apply:
        print("\n미리보기만(AWS에 쓰지 않음). 실행: 같은 명령 끝에 --apply"); return 0

    if stack == "app" and "OriginVerify" in t.get("Parameters", {}):
        params["OriginVerify"] = boto3.client("ssm", region_name=pf["region"]).get_parameter(
            Name=a["aws"]["web"]["originVerifyParam"], WithDecryption=True)["Parameter"]["Value"]
    cfn = boto3.client("cloudformation", region_name=pf["region"])
    cs = f"q07-import-{int(time.time())}"
    # 스택 태그는 가져오기 때 붙일 수 없다(ValidationError). 다음 up.sh 단계(deploy --tags)가 붙인다
    cfn.create_change_set(
        StackName=name, ChangeSetName=cs, ChangeSetType="IMPORT", TemplateBody=json.dumps(t),
        Capabilities=["CAPABILITY_NAMED_IAM"],
        Parameters=[{"ParameterKey": k, "ParameterValue": v} for k, v in params.items()],
        ResourcesToImport=[{"ResourceType": typ, "LogicalResourceId": k, "ResourceIdentifier": {key: val}} for k, (typ, key, val) in m.items()],
    )
    params.pop("OriginVerify", None)
    print("변경 세트 만드는 중...")
    try:
        cfn.get_waiter("change_set_create_complete").wait(StackName=name, ChangeSetName=cs)
    except Exception:
        d = cfn.describe_change_set(StackName=name, ChangeSetName=cs)
        sys.exit(f"중단: 변경 세트 실패 → {d.get('StatusReason')}\n정리: aws cloudformation delete-stack --stack-name {name} (REVIEW_IN_PROGRESS 빈 스택)")
    d = cfn.describe_change_set(StackName=name, ChangeSetName=cs)
    for c in d["Changes"]:
        r = c["ResourceChange"]; print(f"  {r['Action']:8} {r['LogicalResourceId']:22} {r['ResourceType']}")
    if input("\n위 자원을 스택으로 가져올까요? (y = 실행) ").strip() != "y":
        cfn.delete_change_set(StackName=name, ChangeSetName=cs)
        print(f"취소. 빈 스택 정리: aws cloudformation delete-stack --stack-name {name}"); return 1
    cfn.execute_change_set(StackName=name, ChangeSetName=cs)
    print("가져오는 중(1~5분)...")
    cfn.get_waiter("stack_import_complete").wait(StackName=name, WaiterConfig={"Delay": 15, "MaxAttempts": 80})
    print(f"✅ {name}: IMPORT_COMPLETE. 자원은 바뀌지 않았다. 다음: up.sh 해당 단계(일반 배포)로 템플릿 값에 맞춘다")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
