#!/usr/bin/env python3
"""lab-D030: 테이블에 관리자가 없을 때만 SSM 보관 값으로 등록한다(있으면 아무것도 안 함, 여러 번 실행해도 같음).
  사용: python3 admin-seed.py <앱> <테이블>     (up.sh가 app.yaml aws.admin: true인 앱마다 부름)
SSM /app-bird-3/<앱>/admin = {"username","passwordHash"}(admin-set.py --save-ssm 이 만든다). 값은 출력하지 않는다."""
import json
import sys
from datetime import datetime, timezone

import os

import boto3

REGION = os.environ.get("AWS_REGION", "ap-northeast-2")   # up.sh가 settings.yaml region으로 넘김
PREFIX = os.environ.get("NAME", "app-bird-3")


def seed(ssm, table, param: str) -> str:
    if table.query(KeyConditionExpression="pk = :p", ExpressionAttributeValues={":p": "admin"}, Limit=1)["Items"]:
        return "있음"
    try:
        v = json.loads(ssm.get_parameter(Name=param, WithDecryption=True)["Parameter"]["Value"])
    except ssm.exceptions.ParameterNotFound:
        return "보관 값 없음"
    now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    table.put_item(Item={"pk": "admin", "sk": v["username"], "kind": "admin", "passwordHash": v["passwordHash"], "updatedAt": now})
    return "등록"


def main() -> None:
    app, table = sys.argv[1], sys.argv[2]
    param = f"/{PREFIX}/{app}/admin"
    r = seed(boto3.client("ssm", region_name=REGION), boto3.resource("dynamodb", region_name=REGION).Table(table), param)
    msg = {"있음": "✅ 관리자 이미 있음(그대로 둠)",
           "등록": "✅ 관리자 등록(SSM 보관 값)",
           "보관 값 없음": f"⚠ 관리자 없음 + SSM {param} 없음 → 손으로 services/app-bird-2/scripts/admin-set.py --settings <앱 settings.json> --save-ssm {param} (manual/README)"}[r]
    print(f"   [{app}] " + msg)
    sys.exit(0)


if __name__ == "__main__":
    main()
