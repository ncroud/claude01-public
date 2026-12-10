#!/usr/bin/env python3
"""백업 버킷(app-bird-3-backup 스택) 다루기: DynamoDB 백업·되살리기, 백업 없이 지운 것의 기록(lab-D036 f·g, lab-Q44 ⑤).
AWS CLI만 쓴다(CloudShell에 boto3가 없어도 됨). 항목 값은 화면에 내지 않는다(건수·크기·이름만).

  python3 backup.py save <테이블>              테이블 전체를 dynamodb/<테이블>/<UTC 시각>.json 에 저장하고 건수 확인
  python3 backup.py restore <테이블> [시각|latest|none]
                                               테이블이 비어 있을 때만 되살림(데이터가 있으면 덮어쓰지 않음). 기본 latest
  python3 backup.py list <테이블>              백업 목록(시각·건수는 이름·크기만)
  python3 backup.py mark <무엇> <설명>          백업 없이 지운 기록 deleted/<UTC 시각>-<무엇>.json(무엇·언제·어느 명령)
  python3 backup.py why <무엇>                  가장 최근 지운 기록 한 줄(없으면 아무것도 출력 안 함)
  python3 backup.py empty <버킷>                버킷 안 객체를 모든 버전까지 지움(버킷 삭제 전, 백업 버킷은 거부)
종료 코드: 0 성공, 1 실패(건수 다름 등), 2 사용법·준비 안 됨(버킷 없음 등)."""
import datetime, json, os, subprocess, sys, tempfile

REGION = os.environ.get("AWS_REGION", "ap-northeast-2")
STACK = "app-bird-3-backup"


def aws(*args, data=None, check=True):
    r = subprocess.run(["aws", "--region", REGION, *args], input=data, capture_output=True, text=True)
    if check and r.returncode != 0:
        sys.exit(f"중단: aws {' '.join(args[:2])} 실패: {r.stderr.strip()[:300]}")
    return r


def bucket():
    r = aws("cloudformation", "describe-stacks", "--stack-name", STACK, "--query",
            "Stacks[0].Outputs[?OutputKey=='BackupBucketName'].OutputValue", "--output", "text", check=False)
    b = r.stdout.strip()
    if r.returncode != 0 or not b or b == "None":
        print(f"중단: 백업 버킷 없음({STACK} 스택, up.sh backup 단계가 만듦)", file=sys.stderr)
        sys.exit(2)
    return b


def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def scan_all(table):
    # CLI가 페이지를 자동으로 이어 읽는다. 항목은 DynamoDB 타입 형식({"S": ..} 등) 그대로
    return json.loads(aws("dynamodb", "scan", "--table-name", table, "--output", "json").stdout).get("Items", [])


def count(table):
    return int(json.loads(aws("dynamodb", "scan", "--table-name", table, "--select", "COUNT", "--output", "json").stdout)["Count"])


def save(table):
    b = bucket()
    items = scan_all(table)
    stamp = now()
    key = f"dynamodb/{table}/{stamp}.json"
    body = json.dumps({"table": table, "savedAt": stamp, "count": len(items), "items": items}, ensure_ascii=False)
    aws("s3", "cp", "-", f"s3://{b}/{key}", "--only-show-errors", data=body)
    back = json.loads(aws("s3", "cp", f"s3://{b}/{key}", "-").stdout)   # 올라간 파일을 다시 읽어 건수 확인
    if back.get("count") != len(items) or len(back.get("items", [])) != len(items):
        sys.exit(f"중단: 백업 건수 다름(테이블 {len(items)}, 파일 {len(back.get('items', []))}) → 지우지 말 것")
    print(f"   ✅ 백업 {table}: {len(items)}건, {len(body.encode())}바이트 → {key}")
    print(stamp)   # 마지막 줄: 시각(down.sh가 기록에 씀)


def backups(table, b):
    r = aws("s3api", "list-objects-v2", "--bucket", b, "--prefix", f"dynamodb/{table}/", "--query", "Contents[].[Key,Size]", "--output", "json")
    rows = json.loads(r.stdout) or []
    return sorted(rows)   # 이름이 UTC 시각이라 정렬 = 시간순


def list_(table):
    b = bucket()
    rows = backups(table, b)
    if not rows:
        print(f"   백업 없음({table})"); return
    for k, s in rows:
        print(f"   {k.rsplit('/', 1)[-1][:-5]}  {s}바이트")


def restore(table, which="latest"):
    if which == "none":
        print(f"   되살리기 안 함(--restore none)"); return
    n = count(table)
    if n:
        print(f"   [{table}] 데이터 {n}건 있음 → 되살리지 않음(덮어쓰지 않음)"); return
    b = bucket()
    rows = backups(table, b)
    if not rows:
        print(f"   [{table}] 비어 있고 백업 없음 → 빈 채로 진행(관리자는 admin 단계가 등록)"); return
    if which == "latest":
        key = rows[-1][0]
    else:
        key = f"dynamodb/{table}/{which}.json"
        if key not in [k for k, _ in rows]:
            sys.exit(f"중단: 백업 {which} 없음(목록: python3 services/app-bird-3/ops/backup.py list {table})")
    data = json.loads(aws("s3", "cp", f"s3://{b}/{key}", "-").stdout)
    items = data.get("items", [])
    for i in range(0, len(items), 25):   # BatchWriteItem 한 번에 25개
        req = {table: [{"PutRequest": {"Item": it}} for it in items[i:i + 25]]}
        for attempt in range(8):
            with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
                json.dump(req, f); path = f.name
            try:
                r = json.loads(aws("dynamodb", "batch-write-item", "--request-items", f"file://{path}", "--output", "json").stdout)
            finally:
                os.unlink(path)
            req = r.get("UnprocessedItems") or {}
            if not req:
                break
            subprocess.run(["sleep", str(min(2 ** attempt, 20))])
        else:
            sys.exit(f"중단: 되살리기 중 처리 안 된 항목이 남음({table}) → 테이블을 비우고 다시 시도")
    got = count(table)
    if got != len(items):
        sys.exit(f"중단: 되살린 건수 다름(백업 {len(items)}, 테이블 {got})")
    print(f"   ✅ 되살림 {table}: {data.get('savedAt')} 백업 {got}건")


def mark(what, desc):
    b = bucket()
    stamp = now()
    rec = {"what": what, "at": stamp, "desc": desc, "command": os.environ.get("BACKUP_CMD", "")}
    aws("s3", "cp", "-", f"s3://{b}/deleted/{stamp}-{what}.json", "--only-show-errors", data=json.dumps(rec, ensure_ascii=False))
    print(f"   기록: {what} 지움({stamp})")


def why(what):
    r = aws("cloudformation", "describe-stacks", "--stack-name", STACK, "--query",
            "Stacks[0].Outputs[?OutputKey=='BackupBucketName'].OutputValue", "--output", "text", check=False)
    b = r.stdout.strip()
    if r.returncode != 0 or not b or b == "None":
        return
    rows = json.loads(aws("s3api", "list-objects-v2", "--bucket", b, "--prefix", "deleted/", "--query", "Contents[].Key", "--output", "json").stdout) or []
    rows = sorted(k for k in rows if k.endswith(f"-{what}.json"))
    if not rows:
        return
    rec = json.loads(aws("s3", "cp", f"s3://{b}/{rows[-1]}", "-").stdout)
    print(f"{rec['at']} {rec.get('command') or ''} 로 지움 — {rec.get('desc', '')}".replace("  ", " "))


def empty(b):
    if b.startswith("app-bird-3-backup"):
        sys.exit("중단: 백업 버킷은 비우지 않음")
    if aws("s3api", "head-bucket", "--bucket", b, check=False).returncode != 0:
        print(f"   버킷 {b} 없음"); return
    n = 0
    while True:
        r = json.loads(aws("s3api", "list-object-versions", "--bucket", b, "--max-items", "1000", "--output", "json").stdout)
        objs = [{"Key": o["Key"], "VersionId": o["VersionId"]} for o in (r.get("Versions") or []) + (r.get("DeleteMarkers") or [])]
        if not objs:
            break
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
            json.dump({"Objects": objs, "Quiet": True}, f); path = f.name
        try:
            aws("s3api", "delete-objects", "--bucket", b, "--delete", f"file://{path}")
        finally:
            os.unlink(path)
        n += len(objs)
    print(f"   버킷 {b} 비움({n}개)")


def main(a):
    if len(a) >= 2 and a[0] == "save": return save(a[1])
    if len(a) >= 2 and a[0] == "restore": return restore(a[1], a[2] if len(a) > 2 else "latest")
    if len(a) >= 2 and a[0] == "list": return list_(a[1])
    if len(a) >= 3 and a[0] == "mark": return mark(a[1], " ".join(a[2:]))
    if len(a) >= 2 and a[0] == "why": return why(a[1])
    if len(a) >= 2 and a[0] == "empty": return empty(a[1])
    print(__doc__, file=sys.stderr); sys.exit(2)


if __name__ == "__main__":
    main(sys.argv[1:])
