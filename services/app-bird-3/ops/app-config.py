#!/usr/bin/env python3
"""앱 목록과 앱별 AWS 값의 단일 출처: cluster/apps/<앱>/app.yaml(aws 블록). up.sh·down.sh·admin-seed.py가 이것만 읽는다.
  python3 app-config.py apps                 # aws 블록이 있는 앱 이름(한 줄에 하나)
  python3 app-config.py identities           # cluster 스택 AppIdentities: 앱.네임스페이스.서비스계정,...
  python3 app-config.py params <앱> <data|edge|app>   # 스택 매개변수 KEY=VAL(한 줄에 하나)
  python3 app-config.py get <앱> <키>        # 예: admin, table, web.domain
  python3 app-config.py zones                # base 스택 DnsZoneIds: 모든 앱 호스팅 영역(쉼표)
  python3 app-config.py describe <앱>        # 이 앱의 구성(AWS 자원·클러스터 파일) 표
  python3 app-config.py readme               # 각 앱 README.md의 "구성" 칸을 describe 결과로 다시 씀
  python3 app-config.py check                # 형식 검사 + README 구성 칸이 최신인지(CI·up.sh 첫 단계)"""
import pathlib, re, sys
import yaml

APPS = pathlib.Path(__file__).resolve().parents[1] / "cluster" / "apps"
NAME = re.compile(r"^[a-z][a-z0-9-]{1,20}$")
HOST = re.compile(r"^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$")
KEYS = {"serviceAccount", "table", "admin", "web"}
WEB = {"domain", "originDomain", "frontendBucket", "hostedZoneId"}
EXTDNS = pathlib.Path(__file__).resolve().parents[1] / "cluster" / "platform" / "external-dns" / "values.yaml"


def load() -> dict:
    out = {}
    for f in sorted(APPS.glob("*/app.yaml")):
        a = yaml.safe_load(f.read_text()) or {}
        if a.get("aws"):
            out[a["name"]] = a
    return out


def errors(apps: dict) -> list:
    e = []
    for n, a in apps.items():
        w = a["aws"]
        if not NAME.match(n): e.append(f"{n}: 앱 이름 형식")
        if set(w) - KEYS: e.append(f"{n}: 모르는 aws 키 {sorted(set(w) - KEYS)}")
        if "serviceAccount" in w and not NAME.match(str(w["serviceAccount"])): e.append(f"{n}: serviceAccount 형식")
        if "table" in w and not re.match(r"^app-bird-3-[a-z0-9-]+$", str(w["table"])): e.append(f"{n}: table은 app-bird-3-로 시작(IAM 범위)")
        if w.get("admin") and "table" not in w: e.append(f"{n}: admin은 table이 있어야 함")
        if "web" in w:
            web = w["web"] or {}
            if set(web) != WEB: e.append(f"{n}: web에는 {sorted(WEB)}가 모두 있어야 함")
            for k in ("domain", "originDomain"):
                if k in web and not HOST.match(str(web[k])): e.append(f"{n}: web.{k} 형식")
            if "hostedZoneId" in web and not re.match(r"^Z[A-Z0-9]{5,31}$", str(web["hostedZoneId"])): e.append(f"{n}: web.hostedZoneId 형식")
            if "frontendBucket" in web and not str(web["frontendBucket"]).startswith("app-bird-3-"): e.append(f"{n}: frontendBucket은 app-bird-3-로 시작")
    doms = [a["aws"]["web"]["domain"] for a in apps.values() if "web" in a["aws"] and a["aws"]["web"]]
    if len(doms) != len(set(doms)): e.append("도메인이 겹침")
    # external-dns(Git, ArgoCD가 적용)가 모든 앱의 원본 이름·영역을 다루는지
    v = yaml.safe_load(EXTDNS.read_text())
    filt = set(v.get("domainFilters") or [])
    zf = {x.split("=", 1)[1] for x in v.get("extraArgs") or [] if x.startswith("--zone-id-filter=")}
    for n, a in apps.items():
        web = a["aws"].get("web") or {}
        if web.get("originDomain") and web["originDomain"] not in filt: e.append(f"{n}: external-dns values.yaml domainFilters에 {web['originDomain']} 추가 필요")
        if web.get("hostedZoneId") and web["hostedZoneId"] not in zf: e.append(f"{n}: external-dns values.yaml에 --zone-id-filter={web['hostedZoneId']} 추가 필요")
    return e


def params(n: str, a: dict, stack: str) -> list:
    w, web = a["aws"], (a["aws"].get("web") or {})
    p = [f"AppName={n}"]
    if stack == "data":
        p.append(f"TableName={w.get('table', '')}")
    elif stack == "edge":
        p += [f"Domain={web['domain']}", f"HostedZoneId={web['hostedZoneId']}"]
    elif stack == "app":
        p += [f"TableName={w.get('table', '')}", f"Domain={web.get('domain', '')}",
              f"OriginDomain={web.get('originDomain', '')}", f"FrontendBucketName={web.get('frontendBucket', '')}", f"HostedZoneId={web.get('hostedZoneId', '')}"]
    return p


BEGIN, END = "<!-- 구성: 자동 생성(ops/app-config.py readme), 손으로 고치지 않음 -->", "<!-- 구성 끝 -->"


def describe(n: str, a: dict) -> str:
    w, web = a["aws"], (a["aws"].get("web") or {})
    d = APPS / n
    files = sorted(str(f.relative_to(d)) for f in d.rglob("*") if f.is_file() and f.name != "README.md")
    has = lambda b: "✅" if b else "—"
    r = [BEGIN, f"## 구성 (`app.yaml` 기준)", "",
         "| 부분 | 있음 | 자원 | 만드는 곳 |", "|---|---|---|---|",
         f"| 이미지 | ✅ | ECR `app-bird-3/{n}` | `aws/cfn/app-data.yaml` |",
         f"| 데이터 | {has('table' in w)} | {'DynamoDB `' + w['table'] + '`' if 'table' in w else '없음'} | `aws/cfn/app-data.yaml` |",
         f"| AWS 권한 | {has('serviceAccount' in w)} | {'역할 `app-bird-3-' + n + '` ↔ `' + a['namespace'] + '/' + str(w['serviceAccount']) + '`' if 'serviceAccount' in w else '없음'} | `aws/cfn/app.yaml` + `cluster.yaml` |",
         f"| 관리자 자동 등록 | {has(w.get('admin'))} | {'SSM `/app-bird-3/' + n + '/admin`' if w.get('admin') else '없음'} | `ops/up.sh` admin |",
         f"| 화면·CDN | {has(bool(web))} | {'`' + web['domain'] + '`(영역 `' + web['hostedZoneId'] + '`) → CloudFront → S3 `' + web['frontendBucket'] + '`' if web else '없음'} | `aws/cfn/app.yaml`, `app-edge.yaml` |",
         f"| API 공개 | {has(bool(a.get('ingressServices')))} | {'`' + web.get('domain', '?') + '/api` → CloudFront → `' + web.get('originDomain', '?') + '`(ALB) → Service ' + ', '.join(a['ingressServices']) if a.get('ingressServices') else '없음(클러스터 안에서만)'} | `ingress/`(LB Controller·external-dns) |",
         "", f"클러스터 안(네임스페이스 `{a['namespace']}`, ArgoCD가 Git에서 올림): " + ", ".join(f"`{f}`" for f in files), END]
    return "\n".join(r)


def readme_ok(n: str, a: dict, write=False) -> bool:
    f = APPS / n / "README.md"
    t = f.read_text() if f.exists() else f"# 앱 `{n}`\n"
    new = describe(n, a)
    if BEGIN in t:
        out = t[:t.index(BEGIN)] + new + t[t.index(END) + len(END):]
    else:
        lines = t.split("\n", 1)
        out = lines[0] + "\n\n" + new + "\n" + ("\n" + lines[1] if len(lines) > 1 else "")
    if write and out != t: f.write_text(out)
    return out == t


def main(argv):
    apps = load()
    cmd = argv[0] if argv else "check"
    if cmd == "check":
        e = errors(apps)
        if not e: e += [f"{n}: README.md 구성 칸이 오래됨 → python3 services/app-bird-3/ops/app-config.py readme" for n, a in apps.items() if not readme_ok(n, a)]
        for x in e: print("❌", x)
        if not e: print(f"✅ 앱 {len(apps)}개: {', '.join(apps) or '-'}")
        return 1 if e else 0
    if errors(apps): print("중단: app.yaml 형식 오류(python3 app-config.py check)", file=sys.stderr); return 1
    if cmd == "apps":
        print("\n".join(apps))
    elif cmd == "identities":
        print(",".join(f"{n}.{a['namespace']}.{a['aws']['serviceAccount']}" for n, a in apps.items() if "serviceAccount" in a["aws"]))
    elif cmd == "params":
        print("\n".join(params(argv[1], apps[argv[1]], argv[2])))
    elif cmd == "get":
        v = apps[argv[1]]["aws"]
        for k in argv[2].split("."):
            v = (v or {}).get(k, "") if isinstance(v, dict) else ""
        print("true" if v is True else "" if v in (False, None) else v)
    elif cmd == "zones":
        print(",".join(sorted({a["aws"]["web"]["hostedZoneId"] for a in apps.values() if a["aws"].get("web")})))
    elif cmd == "describe":
        print(describe(argv[1], apps[argv[1]]))
    elif cmd == "readme":
        for n, a in apps.items():
            print(("그대로 " if readme_ok(n, a, write=True) else "갱신 ") + n)
    else:
        print(__doc__); return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
