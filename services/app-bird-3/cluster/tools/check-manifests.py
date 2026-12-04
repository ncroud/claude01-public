#!/usr/bin/env python3
"""매니페스트 검사(lab ④ 방식 B, 다중 앱 lab-D021). 클러스터·AWS 접속 없이 Git 안에서만 본다. 저장소 루트에서 실행.
  앱 하나:  kubectl kustomize <앱 폴더> | check-manifests.py app <앱 폴더>   (base + ingress)
  공용:     check-manifests.py common      (ArgoCD 파일, 앱 등록 정보, 플랫폼 부품, ingress)
"""
import fnmatch, pathlib, sys, yaml

CL = pathlib.Path("services/app-bird-3/cluster")
errs = []

def need(cond, msg):
    if not cond:
        errs.append(msg)

def check_obj(o, where):
    if not isinstance(o, dict):
        errs.append(f"{where}: 객체가 아님"); return False
    need(o.get("apiVersion"), f"{where}: apiVersion 없음")
    need(o.get("kind"), f"{where}: kind 없음")
    need((o.get("metadata") or {}).get("name"), f"{where}: metadata.name 없음")
    return True

def load_all(p):
    return [d for d in yaml.safe_load_all(p.read_text()) if d]

def app_info(d):
    a = yaml.safe_load((d / "app.yaml").read_text()) or {}
    return a.get("name"), a.get("namespace")

def allowed_ns():
    for d in load_all(CL / "argocd/projects.yaml"):
        if d["metadata"]["name"] == "apps":
            return [x["namespace"] for x in d["spec"]["destinations"]]
    return []

def check_app(appdir):
    d = pathlib.Path(appdir)
    name, ns = app_info(d)
    docs = [x for x in yaml.safe_load_all(sys.stdin) if x]
    need(docs, f"{name}: kustomize 결과가 비었음")
    kinds = {}
    for o in docs:
        if not check_obj(o, f"{name}:{o.get('kind')}"):
            continue
        kinds.setdefault(o["kind"], []).append(o)
        if o["kind"] == "Namespace":
            need(o["metadata"]["name"] == ns, f"{name}: Namespace 이름이 app.yaml({ns})과 다름")
        else:
            need(o["metadata"].get("namespace") == ns, f"{name}:{o['kind']}: 네임스페이스가 {ns}가 아님")
    for k in ("Namespace", "Deployment"):
        need(k in kinds, f"{name}: {k} 없음")
    for dep in kinds.get("Deployment", []):
        spec = dep["spec"]["template"]["spec"]
        for c in spec["containers"]:
            img = c.get("image", "")
            if img.startswith("app-bird-3/"):
                need(img.startswith(f"app-bird-3/{name}:") and len(img.split(":")[1]) >= 7,
                     f"{name}: 이미지 이름·태그 이상({img}, 기대 app-bird-3/{name}:<커밋>)")
            r = c.get("resources", {})
            need(r.get("limits", {}).get("memory") and r["limits"]["memory"] == r.get("requests", {}).get("memory"),
                 f"{name}: memory requests와 limits가 없거나 다름")
        cms = {v["configMap"]["name"] for v in spec.get("volumes", []) if "configMap" in v}
        gen = {m["metadata"]["name"] for m in kinds.get("ConfigMap", [])}
        need(cms <= gen, f"{name}: ConfigMap 참조가 생성된 이름과 다름({cms} vs {gen})")
    for cm in kinds.get("ConfigMap", []):
        raw = (cm.get("data") or {}).get("settings.json")
        if raw:
            t = yaml.safe_load(raw).get("values", {}).get("service", {}).get("tableName", "")
            need(t.startswith("app-bird-3-"), f"{name}: lab 테이블이 아님({t})")
    return len(docs)

def check_common():
    n = 0
    for p in sorted((CL / "argocd").glob("*.yaml")):
        if p.name == "values.yaml":
            yaml.safe_load(p.read_text()); continue
        for i, o in enumerate(load_all(p)):
            check_obj(o, f"{p}#{i}"); n += 1
    pats = allowed_ns()
    names = set()
    for d in sorted(x for x in (CL / "apps").iterdir() if x.is_dir()):
        if not (d / "app.yaml").exists():
            errs.append(f"{d}: app.yaml 없음(ApplicationSet이 배포하지 않음)"); continue
        name, ns = app_info(d)
        need(name == d.name, f"{d}: app.yaml name({name})이 폴더 이름과 다름")
        need(name not in names, f"{d}: 앱 이름 중복({name})"); names.add(name)
        need(ns and any(fnmatch.fnmatch(ns, p) for p in pats), f"{d}: 네임스페이스 {ns}가 AppProject apps 허용 목록({pats})에 없음")
        need((d / "base/kustomization.yaml").exists(), f"{d}: base/kustomization.yaml 없음")
        need((d / "kustomization.yaml").exists(), f"{d}: kustomization.yaml 없음(ApplicationSet이 앱 폴더를 배포)")
        a = yaml.safe_load((d / "app.yaml").read_text()) or {}
        need(isinstance(a.get("ingressServices"), list), f"{d}: app.yaml에 ingressServices 목록 없음(Ingress 없으면 [], lab-D027)")
        backends = set()
        for p in sorted((d / "ingress").glob("*.yaml")) if (d / "ingress").exists() else []:
            for o in load_all(p):
                for r in (o.get("spec") or {}).get("rules", []):
                    for hp in (r.get("http") or {}).get("paths", []):
                        backends.add(hp["backend"]["service"]["name"])
        need(set(a.get("ingressServices") or []) == backends,
             f"{d}: app.yaml ingressServices({a.get('ingressServices')})가 Ingress 대상 Service({sorted(backends)})와 다름 → 비밀 헤더 조건 누락 위험")
        for p in sorted((d / "ingress").glob("*.yaml")) if (d / "ingress").exists() else []:
            for i, o in enumerate(load_all(p)):
                if check_obj(o, f"{p}#{i}"):
                    need(o["metadata"].get("namespace") == ns, f"{p}: 네임스페이스가 {ns}가 아님")
                    tags = o["metadata"].get("annotations", {}).get("alb.ingress.kubernetes.io/tags", "")
                    need(f"App={name}" in tags, f"{p}: ALB 태그에 App={name} 없음(lab-D023)")
                n += 1
    for d in sorted(x for x in (CL / "platform").iterdir() if x.is_dir()) if (CL / "platform").exists() else []:
        c = yaml.safe_load((d / "component.yaml").read_text()) if (d / "component.yaml").exists() else None
        need(c, f"{d}: component.yaml 없음")
        if c:
            for k in ("name", "namespace", "chart", "repoURL", "version"):
                need(c.get(k), f"{d}: component.yaml에 {k} 없음")
            need((d / "values.yaml").exists(), f"{d}: values.yaml 없음")
    return n, len(names)

if len(sys.argv) >= 3 and sys.argv[1] == "app":
    n = check_app(sys.argv[2]); what = f"앱 {sys.argv[2]} 객체 {n}개"
elif len(sys.argv) == 2 and sys.argv[1] == "common":
    n, a = check_common(); what = f"공용 객체 {n}개, 앱 {a}개"
else:
    sys.exit(__doc__)
if errs:
    print("\n".join("✗ " + e for e in errs), file=sys.stderr); sys.exit(1)
print(f"✓ 매니페스트 검사 통과({what})")
