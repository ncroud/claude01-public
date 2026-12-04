#!/usr/bin/env python3
"""매니페스트 검사(lab ④, 방식 B). 클러스터·AWS 접속 없이 Git 안에서만 본다.
입력: kustomize로 묶은 결과(표준입력). 저장소 루트에서 실행.
  kubectl kustomize services/app-bird-3/cluster/apps/calc/base | python3 services/app-bird-3/cluster/tools/check-manifests.py
"""
import pathlib, sys, yaml

ROOT = pathlib.Path("services/app-bird-3/cluster")
NS = "lab-calc"
errs = []

def need(cond, msg):
    if not cond:
        errs.append(msg)

def check_obj(o, where):
    need(isinstance(o, dict), f"{where}: 객체가 아님")
    if not isinstance(o, dict):
        return
    need(o.get("apiVersion"), f"{where}: apiVersion 없음")
    need(o.get("kind"), f"{where}: kind 없음")
    need((o.get("metadata") or {}).get("name"), f"{where}: metadata.name 없음")

# 1) kustomize 결과(앱 본체)
docs = [d for d in yaml.safe_load_all(sys.stdin) if d]
need(docs, "kustomize 결과가 비었음")
kinds = {}
for d in docs:
    check_obj(d, f"base:{d.get('kind')}/{(d.get('metadata') or {}).get('name')}")
    kinds.setdefault(d.get("kind"), []).append(d)
    if d.get("kind") != "Namespace":
        need((d.get("metadata") or {}).get("namespace") == NS, f"base:{d.get('kind')}: 네임스페이스가 {NS}가 아님")
for k in ("Namespace", "ServiceAccount", "Deployment", "Service", "ConfigMap"):
    need(k in kinds, f"base: {k} 없음")
for dep in kinds.get("Deployment", []):
    spec = dep["spec"]["template"]["spec"]
    for c in spec["containers"]:
        img = c.get("image", "")
        need(img.startswith("app-bird-3/calc:") and len(img.split(":")[1]) >= 7,
             f"Deployment: 이미지 태그 이상({img})")
        lim, req = c["resources"]["limits"], c["resources"]["requests"]
        need(lim.get("memory") == req.get("memory"), "Deployment: memory requests≠limits")
    cms = {v["configMap"]["name"] for v in spec.get("volumes", []) if "configMap" in v}
    gen = {(m["metadata"]["name"]) for m in kinds.get("ConfigMap", [])}
    need(cms and cms <= gen, f"Deployment: ConfigMap 참조가 생성된 이름과 다름({cms} vs {gen})")
for cm in kinds.get("ConfigMap", []):
    s = yaml.safe_load(cm["data"]["settings.json"])
    v = s["values"]["service"]
    need(v["tableName"] == "app-bird-3-data", f"ConfigMap: lab 테이블이 아님({v['tableName']})")

# 2) 따로 적용하는 파일(ingress, argocd)
for p in sorted(list((ROOT / "app/ingress").glob("*.yaml")) + list((ROOT / "argocd").glob("*.yaml"))):
    if p.name == "values.yaml":
        yaml.safe_load(p.read_text())  # helm 값: 문법만
        continue
    for i, d in enumerate(x for x in yaml.safe_load_all(p.read_text()) if x):
        check_obj(d, f"{p}#{i}")
        if d.get("kind") == "Application":
            path = d["spec"]["source"]["path"]
            need(pathlib.Path(path, "kustomization.yaml").exists(), f"{p}: source.path 없음({path})")
            need(d["spec"]["destination"]["namespace"] == NS, f"{p}: 배포 대상이 {NS}가 아님")

if errs:
    print("\n".join("✗ " + e for e in errs), file=sys.stderr)
    sys.exit(1)
print(f"✓ 매니페스트 검사 통과(앱 객체 {len(docs)}개 + ingress/argocd)")
