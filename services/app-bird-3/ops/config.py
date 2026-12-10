#!/usr/bin/env python3
"""값의 단일 출처. 공통값 services/app-bird-3/settings.yaml + 앱별 값 cluster/apps/<앱>/app.yaml(aws 블록).
앱 값 = settings.yaml appDefaults 위에 앱 aws 블록을 덮어쓴 것(앱이 쓴 키가 이긴다).
up.sh·down.sh·check-keep.sh·CI는 이 파일만 통해 값을 읽는다.
  python3 config.py show                     # 공통값·앱별 값(최종) 한눈에
  python3 config.py env                      # 셸 변수(NAME, AWS_REGION, EDGE_REGION, TAGS) - steps.sh가 eval
  python3 config.py p <키>                   # 공통값 하나. 예: cluster.nodeTypes (null이면 빈 줄)
  python3 config.py apps                     # aws 블록이 있는 앱 이름(한 줄에 하나)
  python3 config.py get <앱> <키>            # 앱 값(기본값 반영). 예: admin, table, web.domain
  python3 config.py identities               # cluster 스택 AppIdentities: 앱.네임스페이스.서비스계정,...
  python3 config.py secrets                  # 앱별 비밀 헤더 SSM 이름: "<앱> <SSM 이름>"
  python3 config.py zones                    # base 스택 DnsZoneIds: 모든 앱 호스팅 영역(쉼표)
  python3 config.py params <앱> <data|edge|app>   # 스택 매개변수 KEY=VAL(한 줄에 하나)
  python3 config.py describe <앱>            # 이 앱의 구성 표
  python3 config.py gen                      # 생성 파일 갱신: 앱 README.md "구성" 칸, base/05-networkpolicy.yaml, platform/karpenter/manifests/nodepool.yaml
  python3 config.py check                    # 형식 검사 + README 최신 + external-dns 일치 + 값 복사본 일치(lab-D032)(CI·up.sh 첫 단계)"""
import copy, pathlib, re, sys
import yaml

SVC = pathlib.Path(__file__).resolve().parents[1]
PLATFORM = SVC / "settings.yaml"
APPS = SVC / "cluster" / "apps"
EXTDNS = SVC / "cluster" / "platform" / "external-dns" / "values.yaml"
PLATDIR = SVC / "cluster" / "platform"
REGION = re.compile(r"\b(?:us|eu|ap|sa|ca|me|af|il|mx)-(?:north|south|east|west|central|northeast|southeast|northwest|southwest)-[0-9]\b")
POOL = "app-bird-3/pool: platform"   # 안내 문구용
NAME = re.compile(r"^[a-z][a-z0-9-]{1,20}$")
HOST = re.compile(r"^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$")
ZONE = re.compile(r"^Z[A-Z0-9]{5,31}$")
KEYS = {"serviceAccount", "table", "admin", "web", "ecrKeepImages"}   # 앱 aws 블록에 쓸 수 있는 키
WEB = {"domain", "originDomain", "frontendBucket", "hostedZoneId", "originVerifyParam"}
DEFAULTABLE = {"ecrKeepImages", "web"}                                # appDefaults에 둘 수 있는 키
BEGIN, END = "<!-- 구성: 자동 생성(ops/config.py gen), 손으로 고치지 않음 -->", "<!-- 구성 끝 -->"


def platform() -> dict:
    return yaml.safe_load(PLATFORM.read_text())


def merge(base: dict, over: dict) -> dict:
    out = copy.deepcopy(base)
    for k, v in over.items():
        out[k] = merge(out[k], v) if isinstance(v, dict) and isinstance(out.get(k), dict) else v
    return out


NETPOL = "05-networkpolicy.yaml"
KARP = SVC / "cluster" / "platform" / "karpenter" / "manifests" / "nodepool.yaml"


def netpol(pf: dict, n: str, a: dict, apps_all: dict) -> str:
    """앱 네임스페이스의 들어오는 연결: 기본 차단, 같은 네임스페이스·공유 ALB 서브넷·allowFrom 앱만 허용."""
    net = pf["network"]
    allow = a.get("allowFrom") or []
    lines = [f"# 자동 생성(ops/config.py gen). 손으로 고치지 않는다: 앱 {n}에 들어오는 연결은 아래만 허용, 나머지 차단.",
             "# 바꾸려면 cluster/apps/<앱>/app.yaml allowFrom(다른 앱 이름 목록) 또는 settings.yaml network.albSubnetCidr*.",
             "# 적용: settings.yaml cluster.networkPolicy가 true일 때 vpc-cni가 지킨다(false면 객체만 있고 효과 없음).",
             "apiVersion: networking.k8s.io/v1", "kind: NetworkPolicy", "metadata:", "  name: default-ingress", f"  namespace: {a['namespace']}",
             "spec:", "  podSelector: {}", "  policyTypes: [Ingress]", "  ingress:",
             "    - from:   # 같은 앱(네임스페이스) 안", "        - podSelector: {}",
             "    - from:   # 공유 ALB(target-type ip, ALB 전용 서브넷)",
             f"        - ipBlock: {{ cidr: {net['albSubnetCidrC']} }}", f"        - ipBlock: {{ cidr: {net['albSubnetCidrD']} }}",
             "    - from:   # 관측(Prometheus): 프록시 지표 포트만(lab-D037)",
             "        - namespaceSelector:", "            matchLabels: { kubernetes.io/metadata.name: monitoring }",
             "      ports:", "        - { port: 9901, protocol: TCP }"]
    for o in allow:
        ns = apps_all[o]["namespace"]
        lines += [f"    - from:   # allowFrom: 앱 {o}", "        - namespaceSelector:", f"            matchLabels: {{ kubernetes.io/metadata.name: {ns} }}"]
    return "\n".join(lines) + "\n"


def netpol_ok(pf: dict, n: str, a: dict, apps_all: dict, write=False) -> bool:
    f = APPS / n / "base" / NETPOL
    new = netpol(pf, n, a, apps_all)
    old = f.read_text() if f.exists() else ""
    if write and new != old: f.write_text(new)
    return new == old


def karp(pf: dict) -> str:
    """Karpenter 앱 노드 규칙(lab-D033): EC2NodeClass(EC2를 어떻게) + NodePool(어떤 노드를 얼마까지)."""
    n, k = pf["name"], pf["cluster"]["karpenter"]
    types = k.get("nodeTypes") or pf["cluster"]["nodeTypes"]
    cap = {"SPOT": "spot", "ON_DEMAND": "on-demand"}[pf["cluster"]["capacity"]]
    tags = {**pf["tags"], "karpenter.sh/discovery": n}   # check-keep의 "Karpenter EC2 0개"가 이 태그로 찾음
    skip = "    argocd.argoproj.io/sync-options: SkipDryRunOnMissingResource=true   # CRD는 같은 Application의 차트가 만듦"
    return "\n".join([
        "# 자동 생성(ops/config.py gen). 손으로 고치지 않는다: settings.yaml cluster.karpenter·nodeTypes·capacity·tags에서 만든다.",
        "# Karpenter 컨트롤러(파드)가 읽는 규칙. 대기(Pending) 앱 파드가 있으면 이 범위 안에서 앱 노드를 띄우고, 비면 지운다.",
        "apiVersion: karpenter.k8s.aws/v1", "kind: EC2NodeClass", "metadata:", "  name: app", "  annotations:", skip, "spec:",
        f"  role: {n}-eks-node                 # 관리형 노드와 같은 역할(접근 항목이 이미 있음)",
        "  amiSelectorTerms:", "    - alias: al2023@latest             # 최신 AL2023(arm64는 노드 종류가 정함)",
        "  subnetSelectorTerms:", f"    - tags: {{ karpenter.sh/discovery: {n} }}   # base 스택 서브넷 2c·2d",
        "  securityGroupSelectorTerms:", f"    - tags: {{ aws:eks:cluster-name: {n} }}    # EKS 클러스터 보안 그룹(관리형 노드와 같음)",
        "  metadataOptions: { httpEndpoint: enabled, httpTokens: required, httpPutResponseHopLimit: 1 }   # 실행 템플릿과 같게(IMDSv2·홉 1)",
        "  tags:"] + [f"    {a}: {b}" for a, b in tags.items()] + [
        "---", "apiVersion: karpenter.sh/v1", "kind: NodePool", "metadata:", "  name: app", "  annotations:", skip, "spec:",
        "  template:", "    metadata:", "      labels: { app-bird-3/pool: app }   # 앱 Deployment nodeSelector와 같음", "    spec:",
        "      nodeClassRef: { group: karpenter.k8s.aws, kind: EC2NodeClass, name: app }",
        "      requirements:",
        f"        - {{ key: node.kubernetes.io/instance-type, operator: In, values: [{', '.join(types)}] }}",
        f"        - {{ key: karpenter.sh/capacity-type, operator: In, values: [{cap}] }}",
        "        - { key: kubernetes.io/arch, operator: In, values: [arm64] }",
        "  limits:", f"    cpu: \"{k['cpuLimit']}\"                         # Karpenter가 띄운 노드 CPU 합계 상한",
        "  disruption:", f"    consolidationPolicy: {k['consolidation']}   # settings.yaml cluster.karpenter.consolidation",
        f"    consolidateAfter: {k['emptyAfter']}"]) + "\n"


def karp_ok(pf: dict, write=False) -> bool:
    new = karp(pf)
    old = KARP.read_text() if KARP.exists() else ""
    if write and new != old: KARP.parent.mkdir(parents=True, exist_ok=True); KARP.write_text(new)
    return new == old


def load(pf: dict) -> dict:
    """앱 이름 → app.yaml 전체(aws는 기본값을 덮어쓴 최종 값, raw_aws는 앱이 직접 쓴 값)."""
    d = pf.get("appDefaults") or {}
    out = {}
    for f in sorted(APPS.glob("*/app.yaml")):
        a = yaml.safe_load(f.read_text()) or {}
        if not a.get("aws"):
            continue
        raw = a["aws"]
        base = {k: v for k, v in d.items() if k != "web"}
        if "web" in raw:                       # web 기본값은 화면이 있는 앱에만
            base["web"] = d.get("web") or {}
        a["raw_aws"], a["aws"] = raw, fill(merge(base, raw), a["name"])
        out[a["name"]] = a
    return out


def fill(v, app: str):
    """기본값 안의 {app}을 앱 이름으로."""
    if isinstance(v, dict): return {k: fill(x, app) for k, x in v.items()}
    return v.replace("{app}", app) if isinstance(v, str) else v


def dig(v, path: str):
    for k in path.split("."):
        v = v.get(k) if isinstance(v, dict) else None
    return v


def show_val(v) -> str:
    return "true" if v is True else "" if v in (False, None) else ",".join(map(str, v)) if isinstance(v, list) else str(v)


def errors(pf: dict, apps: dict) -> list:
    e = []
    for k in ("name", "region", "edgeRegion", "tags", "network", "cluster", "secrets"):
        if k not in pf: e.append(f"settings.yaml: {k} 없음")
    if set(pf.get("appDefaults") or {}) - DEFAULTABLE: e.append(f"settings.yaml appDefaults: 모르는 키 {sorted(set(pf['appDefaults']) - DEFAULTABLE)}")
    nts = dig(pf, "cluster.nodeTypes")
    if not isinstance(nts, list) or not nts: e.append("settings.yaml cluster.nodeTypes: 목록 1개 이상(예 [c7g.large])")
    else:
        for nt in nts:
            if not re.match(r"^[a-z]+[0-9]+g[a-z]*\.[a-z0-9]+$", str(nt)): e.append(f"settings.yaml cluster.nodeTypes {nt}: arm64(Graviton, 예 c7g.large)만")
        if len({str(nt).split(".")[-1] for nt in nts}) > 1: e.append("settings.yaml cluster.nodeTypes: 크기가 같아야 함(예 모두 large)")
    cap = dig(pf, "cluster.capacity")
    if cap not in ("ON_DEMAND", "SPOT"): e.append("settings.yaml cluster.capacity: ON_DEMAND 또는 SPOT")
    if cap == "SPOT" and isinstance(nts, list) and len(nts) < 2: e.append("settings.yaml cluster.capacity SPOT: nodeTypes를 2개 이상(회수 위험 분산)")
    pn = dig(pf, "cluster.platformNodes")
    pt = pn.get("types") if isinstance(pn, dict) else None
    if not isinstance(pt, list) or not pt: e.append("settings.yaml cluster.platformNodes.types: 목록 1개 이상(관리 노드)")
    else:
        for nt in pt:
            if not re.match(r"^[a-z]+[0-9]+g[a-z]*\.[a-z0-9]+$", str(nt)): e.append(f"settings.yaml cluster.platformNodes.types {nt}: arm64(Graviton)만")
        if len({str(nt).split(".")[-1] for nt in pt}) > 1: e.append("settings.yaml cluster.platformNodes.types: 크기가 같아야 함")
        if cap == "SPOT" and len(pt) < 2: e.append("settings.yaml cluster.platformNodes.types: SPOT이면 2개 이상")
    if not isinstance(pn.get("desired") if isinstance(pn, dict) else None, int) or pn["desired"] < 1: e.append("settings.yaml cluster.platformNodes.desired: 1 이상 정수")
    kp = dig(pf, "cluster.karpenter")
    if not isinstance(kp, dict): e.append("settings.yaml cluster.karpenter 없음(nodeTypes·cpuLimit·consolidation·emptyAfter)")
    else:
        for nt in kp.get("nodeTypes") or []:
            if not re.match(r"^[a-z]+[0-9]+g[a-z]*\.[a-z0-9]+$", str(nt)): e.append(f"settings.yaml cluster.karpenter.nodeTypes {nt}: arm64(Graviton)만")
        if not isinstance(kp.get("cpuLimit"), int) or kp["cpuLimit"] < 1: e.append("settings.yaml cluster.karpenter.cpuLimit: 1 이상 정수(코어)")
        if kp.get("consolidation") not in ("WhenEmpty", "WhenEmptyOrUnderutilized"): e.append("settings.yaml cluster.karpenter.consolidation: WhenEmpty 또는 WhenEmptyOrUnderutilized")
        if not re.match(r"^[0-9]+[smh]$", str(kp.get("emptyAfter"))): e.append("settings.yaml cluster.karpenter.emptyAfter 형식(예 5m)")
    v = dig(pf, "cluster.kubernetesVersion")
    if v is not None and not re.match(r"^1\.[0-9]{2}$", str(v)): e.append("settings.yaml cluster.kubernetesVersion 형식(예 \"1.34\", 따옴표)")
    for k in ("albSubnetCidrC", "albSubnetCidrD"):
        if not re.match(r"^[0-9]+(\.[0-9]+){3}/[0-9]+$", str(dig(pf, f"network.{k}"))): e.append(f"settings.yaml network.{k} 형식(CIDR)")
    if not isinstance(dig(pf, "cluster.networkPolicy"), bool): e.append("settings.yaml cluster.networkPolicy: true 또는 false")
    for n, a in apps.items():
        for o in a.get("allowFrom") or []:
            if o not in apps: e.append(f"{n}: allowFrom의 {o}는 없는 앱")
            elif o == n: e.append(f"{n}: allowFrom에 자기 자신(같은 앱은 기본 허용)")
        k = APPS / n / "base" / "kustomization.yaml"
        if k.exists() and NETPOL not in k.read_text(): e.append(f"{n}: base/kustomization.yaml resources에 {NETPOL} 없음")
    for n, a in apps.items():
        raw, w = a["raw_aws"], a["aws"]
        if not NAME.match(n): e.append(f"{n}: 앱 이름 형식")
        if set(raw) - KEYS: e.append(f"{n}: 모르는 aws 키 {sorted(set(raw) - KEYS)}")
        if "serviceAccount" in w and not NAME.match(str(w["serviceAccount"])): e.append(f"{n}: serviceAccount 형식")
        if "table" in w and not re.match(rf"^{pf['name']}-[a-z0-9-]+$", str(w["table"])): e.append(f"{n}: table은 {pf['name']}-로 시작(IAM 범위)")
        if w.get("admin") and "table" not in w: e.append(f"{n}: admin은 table이 있어야 함")
        if not isinstance(w.get("ecrKeepImages"), int) or not 1 <= w["ecrKeepImages"] <= 1000: e.append(f"{n}: ecrKeepImages는 1~1000")
        if "web" in w:
            web = w["web"] or {}
            if set(web) != WEB: e.append(f"{n}: web에는 {sorted(WEB)}가 모두 있어야 함(hostedZoneId는 appDefaults에서 올 수 있음)")
            for k in ("domain", "originDomain"):
                if k in web and not HOST.match(str(web[k])): e.append(f"{n}: web.{k} 형식")
            if "originVerifyParam" in web and not re.match(rf"^/{pf['name']}/[a-z0-9/-]+$", str(web["originVerifyParam"])): e.append(f"{n}: web.originVerifyParam은 /{pf['name']}/로 시작하는 SSM 이름")
            if "hostedZoneId" in web and not ZONE.match(str(web["hostedZoneId"])): e.append(f"{n}: web.hostedZoneId 형식")
            if "frontendBucket" in web and not str(web["frontendBucket"]).startswith(pf["name"] + "-"): e.append(f"{n}: frontendBucket은 {pf['name']}-로 시작")
    doms = [a["aws"]["web"]["domain"] for a in apps.values() if a["aws"].get("web")]
    if len(doms) != len(set(doms)): e.append("도메인이 겹침")
    origins = [a["aws"]["web"]["originDomain"] for a in apps.values() if a["aws"].get("web")]
    if len(origins) != len(set(origins)): e.append("원본 이름(originDomain)이 겹침: 앱마다 따로(앱끼리 원본 분리)")
    ovs = [a["aws"]["web"]["originVerifyParam"] for a in apps.values() if a["aws"].get("web")]
    if len(ovs) != len(set(ovs)): e.append("비밀 헤더 SSM(originVerifyParam)이 겹침: 앱마다 따로")
    # external-dns(Git, ArgoCD가 적용)가 모든 앱의 영역을 다루는지(이름은 앱 Ingress가 정하므로 목록 없음)
    v = yaml.safe_load(EXTDNS.read_text())
    zf = {x.split("=", 1)[1] for x in v.get("extraArgs") or [] if x.startswith("--zone-id-filter=")}
    for n, a in apps.items():
        web = a["aws"].get("web") or {}
        if web.get("originDomain") and not web["originDomain"].startswith("origin-"): e.append(f"{n}: web.originDomain은 origin-으로 시작(ALB 원본 이름 규칙, 상용 이름과 구분)")
        if web.get("hostedZoneId") and web["hostedZoneId"] not in zf: e.append(f"{n}: external-dns values.yaml에 --zone-id-filter={web['hostedZoneId']} 추가 필요")
    return e + copies(pf, apps)


def has_pool(x) -> bool:
    """값 어디든 nodeSelector: {app-bird-3/pool: platform}이 있나(주석은 안 셈)."""
    if isinstance(x, dict):
        ns = x.get("nodeSelector")
        if isinstance(ns, dict) and ns.get("app-bird-3/pool") == "platform": return True
        return any(has_pool(v) for v in x.values())
    return isinstance(x, list) and any(has_pool(v) for v in x)


def copies(pf: dict, apps: dict) -> list:
    """값 일치(lab-D032): settings.yaml·app.yaml 값이 손으로 쓴 파일에 복사된 곳이 같은지."""
    e = []
    # 리전: cluster/ 아래 yaml에 적힌 AWS 리전은 모두 settings.yaml region
    #   (앱 설정 settings.<앱>.json은 앱 화면 문구라 제외: make-settings.sh --check가 따로 검사)
    for f in sorted((SVC / "cluster").rglob("*")):
        if f.suffix not in (".yaml", ".yml") or not f.is_file(): continue
        for r in sorted(set(REGION.findall(f.read_text()))):
            if r == "us-east-1" and f.name == "dashboard-cloudwatch.yaml": continue  # CloudFront 지표는 AWS가 us-east-1에만 둠
            if r != pf["region"]: e.append(f"{f.relative_to(SVC)}: 리전 {r} ≠ settings.yaml region {pf['region']}")
    # 원본 도메인: 앱 Ingress의 host·external-dns hostname은 app.yaml web.originDomain
    for n, a in apps.items():
        od = (a["aws"].get("web") or {}).get("originDomain")
        if not od: continue
        for f in sorted((APPS / n).rglob("*.yaml")):
            for d in yaml.safe_load_all(f.read_text()):
                if not isinstance(d, dict) or d.get("kind") != "Ingress": continue
                hs = [r.get("host") for r in d.get("spec", {}).get("rules") or []]
                h = (d.get("metadata", {}).get("annotations") or {}).get("external-dns.alpha.kubernetes.io/hostname")
                for x in hs + ([h] if h else []):
                    if x != od: e.append(f"{f.relative_to(SVC)}: Ingress 이름 {x} ≠ app.yaml web.originDomain {od}")
    # 플랫폼 부품 자리: 관리 노드(nodeSelector). 노드마다 도는 부품은 component.yaml allNodes: true
    for c in sorted(PLATDIR.glob("*/component.yaml")):
        if (yaml.safe_load(c.read_text()) or {}).get("allNodes"): continue
        v = c.parent / "values.yaml"
        if not v.exists() or not has_pool(yaml.safe_load(v.read_text())):
            e.append(f"{v.relative_to(SVC)}: nodeSelector {{ {POOL} }} 없음(관리 노드에 둠. 노드마다 도는 부품이면 component.yaml에 allNodes: true)")
    return e


def params(n: str, a: dict, stack: str) -> list:
    w, web = a["aws"], (a["aws"].get("web") or {})
    p = [f"AppName={n}"]
    if stack == "data":
        p += [f"TableName={w.get('table', '')}", f"EcrKeepImages={w['ecrKeepImages']}"]
    elif stack == "edge":
        p += [f"Domain={web['domain']}", f"HostedZoneId={web['hostedZoneId']}"]
    elif stack == "app":
        p += [f"TableName={w.get('table', '')}", f"Domain={web.get('domain', '')}",
              f"OriginDomain={web.get('originDomain', '')}", f"FrontendBucketName={web.get('frontendBucket', '')}",
              f"HostedZoneId={web.get('hostedZoneId', '')}"]
    return p


def describe(pf: dict, n: str, a: dict) -> str:
    w, web, raw = a["aws"], (a["aws"].get("web") or {}), a["raw_aws"]
    d = APPS / n
    files = sorted(str(f.relative_to(d)) for f in d.rglob("*") if f.is_file() and f.name != "README.md")
    has = lambda b: "✅" if b else "—"
    mark = lambda own: "" if own else " (공통 기본값)"
    N = pf["name"]
    r = [BEGIN, "## 구성 (`app.yaml` + `settings.yaml` 기본값)", "",
         "| 부분 | 있음 | 자원 | 만드는 곳 |", "|---|---|---|---|",
         f"| 이미지 | ✅ | ECR `{N}/{n}`, 최근 {w['ecrKeepImages']}개 유지{mark('ecrKeepImages' in raw)} | `aws/cfn/app-data.yaml` |",
         f"| 데이터 | {has('table' in w)} | {'DynamoDB `' + w['table'] + '`' if 'table' in w else '없음'} | `aws/cfn/app-data.yaml` |",
         f"| AWS 권한 | {has('serviceAccount' in w)} | {'역할 `' + N + '-' + n + '` ↔ `' + a['namespace'] + '/' + str(w['serviceAccount']) + '`' if 'serviceAccount' in w else '없음'} | `aws/cfn/app.yaml` + `cluster.yaml` |",
         f"| 관리자 자동 등록 | {has(w.get('admin'))} | {'SSM `/' + N + '/' + n + '/admin`' if w.get('admin') else '없음'} | `ops/up.sh` admin |",
         f"| 화면·CDN | {has(bool(web))} | {'`' + web['domain'] + '`(영역 `' + web['hostedZoneId'] + '`' + mark('hostedZoneId' in (raw.get('web') or {})) + ') → CloudFront → S3 `' + web['frontendBucket'] + '`' if web else '없음'} | `aws/cfn/app.yaml`, `app-edge.yaml` |",
         f"| API 공개 | {has(bool(a.get('ingressServices')))} | {'`' + web.get('domain', '?') + '/api` → CloudFront → `' + web.get('originDomain', '?') + '`(공유 ALB) → Service ' + ', '.join(a['ingressServices']) if a.get('ingressServices') else '없음(클러스터 안에서만)'} | `ingress/`(LB Controller·external-dns) |",
         f"| 들어오는 연결 | ✅ | 같은 앱, 공유 ALB{', 앱 ' + ', '.join(a['allowFrom']) if a.get('allowFrom') else ''}만(나머지 차단) | `base/05-networkpolicy.yaml`(자동 생성), `app.yaml` allowFrom |",
         "", f"클러스터 안(네임스페이스 `{a['namespace']}`, ArgoCD가 Git에서 올림): " + ", ".join(f"`{f}`" for f in files), END]
    return "\n".join(r)


def readme_ok(pf: dict, n: str, a: dict, write=False) -> bool:
    f = APPS / n / "README.md"
    t = f.read_text() if f.exists() else f"# 앱 `{n}`\n"
    new = describe(pf, n, a)
    if BEGIN in t:
        out = t[:t.index(BEGIN)] + new + t[t.index(END) + len(END):]
    else:
        head, _, rest = t.partition("\n")
        out = head + "\n\n" + new + "\n" + ("\n" + rest if rest else "")
    if write and out != t: f.write_text(out)
    return out == t


def flat(d, pre=""):
    for k, v in d.items():
        if isinstance(v, dict): yield from flat(v, f"{pre}{k}.")
        else: yield f"{pre}{k}", v


def show(pf: dict, apps: dict) -> str:
    r = ["== 공통값 (settings.yaml) =="]
    r += [f"  {k:28} {show_val(v) or '(null)'}" for k, v in flat({k: v for k, v in pf.items() if k != 'appDefaults'})]
    r += ["", "== 앱 기본값 (settings.yaml appDefaults, 앱이 덮어쓸 수 있음) =="]
    r += [f"  {k:28} {show_val(v)}" for k, v in flat(pf.get("appDefaults") or {})]
    for n, a in apps.items():
        own = dict(flat(a["raw_aws"]))
        r += ["", f"== 앱 {n} (cluster/apps/{n}/app.yaml, 네임스페이스 {a['namespace']}) =="]
        r += [f"  {k:28} {show_val(v):40} {'' if k in own else '← 공통 기본값'}".rstrip() for k, v in flat(a["aws"])]
    return "\n".join(r)


def main(argv):
    pf = platform()
    apps = load(pf)
    cmd = argv[0] if argv else "check"
    if cmd == "check":
        e = errors(pf, apps)
        if not e: e += [f"{n}: README.md 구성 칸 또는 base/{NETPOL}이 오래됨 → python3 services/app-bird-3/ops/config.py gen" for n, a in apps.items() if not (readme_ok(pf, n, a) and netpol_ok(pf, n, a, apps))]
        if not e and not karp_ok(pf): e.append(f"{KARP.relative_to(SVC)}이 오래됨 → python3 services/app-bird-3/ops/config.py gen")
        for x in e: print("❌", x)
        if not e: print(f"✅ 공통값 + 앱 {len(apps)}개: {', '.join(apps) or '-'}")
        return 1 if e else 0
    if errors(pf, apps): print("중단: settings.yaml/app.yaml 오류(python3 config.py check)", file=sys.stderr); return 1
    if cmd == "show":
        print(show(pf, apps))
    elif cmd == "env":
        tags = " ".join(f"{k}={v}" for k, v in pf["tags"].items())
        print(f"NAME={pf['name']}\nAWS_REGION={pf['region']}\nAWS_DEFAULT_REGION={pf['region']}\nEDGE_REGION={pf['edgeRegion']}\nTAGS=({tags})")
    elif cmd == "p":
        v = dig(pf, argv[1])
        print(str(v).lower() if isinstance(v, bool) else show_val(v))
    elif cmd == "apps":
        print("\n".join(apps))
    elif cmd == "identities":
        print(",".join(f"{n}.{a['namespace']}.{a['aws']['serviceAccount']}" for n, a in apps.items() if "serviceAccount" in a["aws"]))
    elif cmd == "secrets":   # 화면 있는 앱의 '앱 SSM이름'(한 줄에 하나) - install.sh·check-keep이 씀
        print("\n".join(f"{n} {a['aws']['web']['originVerifyParam']}" for n, a in apps.items() if a["aws"].get("web")))
    elif cmd == "zones":
        print(",".join(sorted({a["aws"]["web"]["hostedZoneId"] for a in apps.values() if a["aws"].get("web")})))
    elif cmd == "params":
        print("\n".join(params(argv[1], apps[argv[1]], argv[2])))
    elif cmd == "get":
        print(show_val(dig(apps[argv[1]]["aws"], argv[2])))
    elif cmd == "describe":
        print(describe(pf, argv[1], apps[argv[1]]))
    elif cmd in ("gen", "readme"):
        for n, a in apps.items():
            same = netpol_ok(pf, n, a, apps, write=True)   # 먼저: README가 파일 목록을 적으므로
            same = readme_ok(pf, n, a, write=True) & same
            print(("그대로 " if same else "갱신 ") + n)
        print(("그대로 " if karp_ok(pf, write=True) else "갱신 ") + "karpenter")
    else:
        print(__doc__); return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
