# app-bird-3 — EKS 실습 플랫폼

AWS EKS 위에 GitOps(ArgoCD)로 운영하는 실습용 컨테이너 플랫폼의 인프라 구성과 설계·운영 기록입니다.

## 들어 있는 것

| 경로 | 내용 |
|---|---|
| `services/app-bird-3/` | CloudFormation(VPC·EKS·CloudFront), ArgoCD 설정, Kubernetes 매니페스트, 관측 도구(Prometheus·Grafana), 켜기·끄기 스크립트, 빌드 스크립트 |
| `docs/services/app-bird-3/` | 설계(`infra/infrastructure.md`), 운영 절차(`infra/runbook.md`), 열린 과제·결정 기록(`open-items.md`) |
| `.github/workflows/app-bird-3-*.yml` | 화면 배포·이미지 빌드·매니페스트 갱신 GitHub Actions |

## 공개본에서 가린 정보

이 저장소는 비공개 원본에서 app-bird-3 관련 경로만 골라 이력째 옮긴 공개본입니다.
보안을 위해 아래 값은 과거 모든 커밋에서 자리 표시로 바꿨습니다. 실제로 쓰려면 본인 값으로 바꿔 넣어야 합니다.

| 자리 표시 | 원래 값 |
|---|---|
| `<FRONTEND_BUCKET>` | 화면 파일을 올리는 S3 버킷 이름 |
| `<LOKI_BUCKET>` | 로그(Loki)를 보관하는 S3 버킷 이름 |
| `<CF_DISTRIBUTION_ID>` | CloudFront 배포 ID |
| `<CF_DOMAIN>.cloudfront.net` | CloudFront 기본 도메인 |
| `<HOSTED_ZONE_ID>` | Route 53 호스팅 영역 ID |
| `<ACCOUNT_ID>` | AWS 계정 ID (원본에서도 처음부터 가려 둠) |
| `admin_user` | 관리자 아이디 |
| `<SESSION_LINK>` | 개인 작업 세션 링크 (커밋 메시지의 `Claude-Session` 줄은 삭제) |

- 커밋 작성자는 GitHub noreply 주소로 통일했습니다.
- 앱 코드(app-bird-2: 파드 서버·화면·설정)는 포함하지 않아 이 저장소만으로는 빌드·배포되지 않습니다. 설계·운영 기록과 인프라 구성을 보여 주는 용도입니다. 문서 안의 다른 경로 링크는 깨질 수 있습니다.
- 비밀값(접근 키, 비밀번호, CloudFront 비밀 헤더 값)은 원본에도 저장하지 않았습니다.
- 설계,결정,검증,구현,실험을 Claude Code와 함께 했습니다.
