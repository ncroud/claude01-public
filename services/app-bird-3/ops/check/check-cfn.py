#!/usr/bin/env python3
"""CloudFormation 템플릿 안 IAM 정책이 aws/iam/*.json과 같은지 확인한다(둘 중 하나만 고치는 실수 방지).
사용: python3 check-cfn.py   (다르면 종료 코드 1)"""
import json, pathlib, re, sys

root = pathlib.Path(__file__).resolve().parents[2] / "aws"
pairs = [  # (템플릿, 논리 ID, 키, json 파일)
    ("base.yaml", "LbcRole", "trust", "pod-lab-trust.json"),
    ("base.yaml", "LbcRole", "policy", "pod-lbc-policy.json"),
    ("base.yaml", "ExternalDnsRole", "trust", "pod-lab-trust.json"),
    ("base.yaml", "ExternalDnsRole", "policy", "pod-external-dns-policy.json"),  # 영역 Resource는 매개변수라 비교에서 뺀다
    ("base.yaml", "GrafanaRole", "trust", "pod-lab-trust.json"),
    ("base.yaml", "GrafanaRole", "policy", "pod-grafana-policy.json"),  # CloudWatch 읽기(대시보드)
    ("base.yaml", "KarpenterRole", "trust", "pod-lab-trust.json"),
    ("base.yaml", "KarpenterRole", "policy", "pod-karpenter-policy.json"),  # 공식 1.15.4 정책(SQS 뺌), ${...}는 CloudFormation !Sub
    ("app.yaml", "PodRole", "trust", "pod-lab-trust.json"),
    # 앱 역할 권한은 app.yaml이 테이블 이름으로 만든다(앱마다 다름). iam/pod-lab-policy.json은 손 절차용 기록
]

def block(text: str, rid: str, key: str):
    # 논리 ID 블록 안에서 AssumeRolePolicyDocument / PolicyDocument 뒤의 JSON 객체를 꺼낸다(템플릿은 정책을 JSON 형태로 넣음)
    start = text.index(f"\n  {rid}:\n")
    end = re.search(r"\n  [A-Za-z0-9]+:\n", text[start + 1:])
    body = text[start: start + 1 + end.start()] if end else text[start:]
    m = re.search(r"AssumeRolePolicyDocument:" if key == "trust" else r"(?<!Role)PolicyDocument:", body)
    i = body.index("{", m.end())
    obj, _ = json.JSONDecoder().raw_decode(body[i:])
    return obj

bad = 0
for tpl, rid, key, f in pairs:
    got = block((root / "cfn" / tpl).read_text(), rid, key)
    want = json.loads((root / "iam" / f).read_text())
    for d in (got, want):  # 호스팅 영역 목록은 app.yaml에서 오므로(base DnsZoneIds) 모양만 비교
        for st in d.get("Statement", []):
            if st.get("Sid") == "ChangeLabZoneRecords": st["Resource"] = "<zones>"
    ok = got == want
    bad += not ok
    print(f"{'✅' if ok else '❌'} {tpl} {rid} {key} = iam/{f}")
sys.exit(1 if bad else 0)
