# app-bird-3 CloudFormation 템플릿

손으로 만든 자원(runbook 4-2·4-4, 2026-12-03~04 실측)을 옮긴 템플릿. **앱 이름이 들어간 파일은 없다**: 템플릿에는 값(기본값)이 없다. 공통값은 `../../settings.yaml`, 앱별 값은 `cluster/apps/<앱>/app.yaml`의 `aws:`에 두고, `ops/up.sh`가 `ops/config.py`로 읽어 매개변수로 넘긴다.

| 파일 | 스택 이름 | 리전 | 내용 | 수명 |
|---|---|---|---|---|
| `base.yaml` | `app-bird-3-base` | 서울 | VPC·서브넷 2개·엔드포인트, 역할 4개(eks-cluster·eks-node·lbc·external-dns), 실행 템플릿(IMDSv2) | 유지(Retain) |
| `app-data.yaml` | `app-bird-3-app-<앱>-data` | 서울 | DynamoDB(`table` 있을 때, 삭제 방지·TTL), ECR `app-bird-3/<앱>` | 보존(Retain) |
| `app-edge.yaml` | `app-bird-3-app-<앱>-edge` | us-east-1 | CloudFront 인증서(`web` 있을 때만) | 유지 |
| `app.yaml` | `app-bird-3-app-<앱>` | 서울 | 파드 역할 `app-bird-3-<앱>`, `web`이면 원본 인증서·S3·CloudFront·Route 53 | 유지 |
| `cluster.yaml` | `app-bird-3-cluster` | 서울 | EKS·애드온·노드그룹·Pod Identity(앱 수만큼 반복)·접근 항목 | **켰다 껐다** |

## 설계 메모
- 역할은 base(무료 유지), cluster 스택은 비용 나는 것만.
- 비밀 값 없음: `OriginVerify`(NoEcho)는 up.sh가 앱별 SSM(`app.yaml` `web.originVerifyParam`)에서 읽어 넘긴다. 계정 ID는 `${AWS::AccountId}`.
- `BootstrapClusterCreatorAdminPermissions: false` + 사용자 `lab`·배포 역할 명시. CoreDNS는 노드그룹 뒤.
- 정책은 `../iam/*.json`과 같아야 한다(`ops/check/check-cfn.py`, CI에서 검사).
- `origin-<앱>` 레코드는 템플릿에 없다(external-dns가 만든다).

## 검사 (CI `app-bird-3-manifests`가 같은 것을 돌림)
```bash
python3 services/app-bird-3/ops/config.py check
python3 services/app-bird-3/ops/check/check-cfn.py
cfn-lint --regions ap-northeast-2 -- services/app-bird-3/aws/cfn/{base,cluster,app,app-data}.yaml
cfn-lint --regions us-east-1 -- services/app-bird-3/aws/cfn/app-edge.yaml
```

## 처음 한 번 (아직 실행하지 않음, lab-Q07 결정 필요)
계정에 같은 이름의 자원이 손으로 만들어져 있어 그대로 배포하면 이름 충돌로 실패한다.
- 추천: **base는 새로 만들기**(무료, 손으로 만든 것 삭제 후 스택), **나머지는 가져오기(import)**(데이터·인증서·CloudFront).
- 주의: 템플릿의 CloudFront 정책 이름(`app-bird-3-<앱>-api` 등)이 손으로 만든 이름(`app-bird-3-api` 등)과 달라 가져오면 이름이 바뀐다.

그 뒤로는 `ops/up.sh`·`ops/down.sh`(→ `ops/README.md`).
