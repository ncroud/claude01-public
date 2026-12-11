# app-bird-3 — EKS 실습 플랫폼

AWS EKS 위에 GitOps(ArgoCD)로 운영하는 실습용 컨테이너 플랫폼의 인프라 구성과 설계·운영 기록입니다.
한 사람이 Claude Code와 함께 설계 → 결정 → 구현 → 실험을 반복하며 만든 과정을 이력째 공개합니다.
첫 앱은 수학 도구 app-bird-2이고(코드는 이 저장소에 없음), 이 저장소는 그 앱을 담는 **플랫폼 쪽**입니다.

## 한눈에 보기

| 항목 | 결과 | 근거 |
|---|---|---|
| 켜기(명령 1개, 빈 상태 → 서비스) | 약 22분 (클러스터 10분 · ArgoCD 7분) | 실험 31 |
| 끄기(명령 1개, 남김 자원 점검 포함) | 약 9분, 클러스터 비용 0 | 실험 33 |
| 켜져 있을 때 비용 | 시간당 약 $0.19 (스팟·Graviton, NAT 없음) | infrastructure 7장 |
| 자동 늘리기 | 과부하에서 파드 2 → 6개, 노드 2 → 4대까지 약 1분 40초 | 실험 32 |
| 대표 문제 해결 | 켠 직후 간헐적 502 → CloudFront가 "주소 없음" DNS 응답을 15분 기억한 것으로 확정, SOA 60초로 해결 | 실험 32, lab-Q38 |

구성: CloudFront → ALB → pod(Envoy 사이드카 → 앱 파드) · EKS(관리 노드 그룹 + Karpenter 앱 노드)
· KEDA(CPU or 503 비율로 늘리기) · ArgoCD · external-dns · Prometheus/Grafana · Loki/Alloy(S3) · DynamoDB

## 읽는 순서

| 순서 | 문서 | 무엇을 알 수 있나 |
|---|---|---|
| 1 | `docs/services/app-bird-3/prd.md` | 무엇을 왜 만드는지(목표·비목표) |
| 2 | `docs/services/app-bird-3/infra/infrastructure.md` | 전체 설계(네트워크·클러스터·비용·보안) |
| 3 | `docs/services/app-bird-3/decisions.md` | 왜 이렇게 정했는지(결정과 버린 안) |
| 4 | `docs/services/app-bird-3/infra/experiments.md` | 실제로 해 보니 어땠는지(수치·실패·판단) |
| 5 | `docs/services/app-bird-3/infra/runbook.md` | 켜고 끄고 시험하는 절차 |
| 6 | `services/app-bird-3/README.md` | 코드 폴더 안내(자동 / 손작업 구분) |

## 번호 읽는 법

| 표기 | 뜻 | 있는 곳 |
|---|---|---|
| `lab-D037` | 결정(Decision) 37번 | `decisions.md`, 요약은 `decision-ledger.md` |
| `lab-Q38` | 열린 질문(Question) 38번, 정해지면 결정이 됨 | `open-items.md` |
| `실험 32` | 검증 기록(명령·결과·판단) | `infra/experiments.md` |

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
- 앱 코드가 없어 이 저장소만으로는 빌드·배포되지 않습니다. 설계·운영 기록과 인프라 구성을 보여 주는 용도입니다. 문서 안의 다른 경로 링크는 깨질 수 있습니다.
- 비밀값(접근 키, 비밀번호, CloudFront 비밀 헤더 값)은 원본에도 저장하지 않았습니다.
- 설계,결정,검증,구현,실험을 Claude Code와 함께 했습니다.
