# AWS 자원은 어디에 정의돼 있나

자원 종류별 폴더(ecr/, dynamodb/ …)를 두지 않고 **수명별 템플릿 파일**로 묶는다(함께 만들고 함께 남는 것끼리). `iam/`만 따로 있는 이유: 정책 JSON 원본이라 CI가 템플릿과 같은지 비교한다.

| 자원 | 파일 | 수명 |
|---|---|---|
| VPC·서브넷·엔드포인트 | `cfn/base.yaml` | 유지 |
| IAM 역할(eks-cluster·eks-node·lbc·external-dns) | `cfn/base.yaml` (정책 원본 `iam/`) | 유지 |
| 노드 실행 템플릿 | `cfn/base.yaml` | 유지 |
| **ECR** `app-bird-3/<앱>` | `cfn/app-data.yaml` | **보존**(지우지 않음) |
| **DynamoDB** `app.yaml`의 `table` | `cfn/app-data.yaml` | **보존**(삭제 방지) |
| CloudFront 인증서(us-east-1) | `cfn/app-edge.yaml` | 유지 |
| 파드 역할 `app-bird-3-<앱>` | `cfn/app.yaml` (신뢰 원본 `iam/pod-lab-trust.json`) | 유지 |
| 원본 인증서·S3 화면·CloudFront·Route 53 | `cfn/app.yaml` | 유지 |
| EKS·노드그룹·애드온·Pod Identity·접근 항목 | `cfn/cluster.yaml` | 켰다 껐다 |
| SSM 비밀 값 | 없음(손, `manual/README.md`) | 유지 |

손으로 만들고 지우는 방법: `../manual/README.md`.
