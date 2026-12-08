# 템플릿과 비교하는 정책 원본

CloudFormation 템플릿(`../cfn/`) 안의 정책은 이 JSON과 같아야 한다. CI가 `ops/check/check-cfn.py`로 비교한다(한쪽만 고치는 실수 방지).
손으로 적용하는 정책(사람 권한, CI 역할)은 `../../manual/iam/`.

| 파일 | 쓰는 곳 |
|---|---|
| `pod-lab-trust.json` | 파드 역할 신뢰 정책(EKS Pod Identity). `base.yaml` LbcRole·ExternalDnsRole, `app.yaml` PodRole이 모두 같은 것 |
| `pod-lbc-policy.json` | `base.yaml` LbcRole: AWS Load Balancer Controller 공식 정책(v3.7.1 `docs/install/iam_policy.json` 그대로). 차트를 올리면 같은 버전으로 바꾼다 |
| `pod-external-dns-policy.json` | `base.yaml` ExternalDnsRole. 호스팅 영역 목록은 앱 값에서 오므로(`config.py zones`) 비교에서 뺀다 |
| `pod-karpenter-policy.json` | `base.yaml` KarpenterRole: Karpenter 1.15.4 공식 getting-started CloudFormation 예시의 정책 5개를 합친 것(Interruption=SQS 정책은 뺌, lab-D033). 클러스터 이름은 app-bird-3, 노드 역할은 `${EksNodeRole.Arn}`. 차트를 올리면 같은 버전으로 바꾼다 |

앱 파드 역할의 권한(테이블)은 `app.yaml` 템플릿이 앱의 `table` 값으로 만든다.
