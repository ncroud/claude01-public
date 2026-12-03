# app-bird-3 결정 출처 대장

> 상태: **운영 문서** | 위치: `docs/services/app-bird-3/` | 라벨 뜻·유지 규칙은 `common/decision-ledger.md` 0·1장.

## 2. 번복·변경 이력
| # | 주제 | 이전 | 이후 | 주체 |
|---|---|---|---|---|
| 1 | VPC 위치 | 다시 만드는 스택(EKS와 함께 삭제) | 남겨 두는 스택(무료, RDS·ElastiCache 자리) | Claude 제안, 사용자 대화 2026-12-03 |
| 2 | CloudFront 도입 시점 | ALB 직결로 먼저 익히고 나중에 추가(Claude 제안) | 처음부터 CloudFront 하나로 고정 | 사용자 2026-12-03 |
| 4 | 설치 순서 | 화면(S3·CloudFront)은 5단계, 클러스터 뒤 | 화면을 2단계로 앞당김(클러스터 없이 뜸) | 사용자 2026-12-03 |
| 5 | 이미지 CI 실행 방식 | `main` 앱 코드 변경 시 자동 | 자동/수동 선택(저장소 변수 `LAB_IMAGE_AUTO`, 기본 수동) | 사용자 2026-12-03 |
| 3 | 새 앱 작성 여부 | app-bird-3을 새 서비스로 작성 검토 | 앱은 app-bird-2 재사용, 플랫폼만 작성 | 사용자 2026-12-03 |
| 6 | 파드용 코드 위치 | `backend/api`에 스위치 `CALC_DISPATCH` 추가(상용 코드 변경) | `services/app-bird-2/pod/` 별도 작업공간, `backend/`는 원복(lab-D014) | 사용자 2026-12-03 |
| 8 | 이미지 CI 기본값 | 수동(변수 `LAB_IMAGE_AUTO=true`일 때만 자동) | 자동(코드 변경 시), 끄기는 `LAB_IMAGE_AUTO=false`. 시크릿 없으면 건너뜀 | 사용자 2026-12-03 |
| 9 | 비동기 작업 처리 | 받은 파드 메모리 대기열(파드에 고정) | SQS 공유 대기열(lab-D015) | 사용자 2026-12-03 |
| 7 | Dockerfile 위치 | `services/app-bird-2/Dockerfile` | `services/app-bird-3/image/Dockerfile`(포장 방법과 앱 소스 분리) | 사용자 2026-12-03 |

## 4. 질문(lab-Q) 항목별 출처·비고
| ID | 주제 | 출처·비고 |
|---|---|---|
| lab-Q01 | 앱 지표 엔드포인트 | 관측 설계 대화(2026-12-03). app-bird-2 코드에 Prometheus 엔드포인트가 없는 것으로 보임 |
| lab-Q02 | 상용과 lab 이미지 빌드 연결 | CI/CD 도식 대화(2026-12-03) |
| lab-Q03 | IAM 권한 추가 | `services/app-bird-2/infra/infrastructure.md` 5-1의 `calc-operators` 범위 확인. 2026-12-03 lab-D013으로 확정 |
| lab-Q04 | 노드 크기·대수 | 비용 비교 대화(2026-12-03), 추정치 |
| lab-Q05 | 인프라 변경의 CI 전환 | CI/CD 도식 대화(2026-12-03) |
| lab-Q06 | 클러스터 꺼짐 안내 | 구성 흐름 대화(2026-12-03) |
| lab-Q07 | import 방식 | 멱등성 대화(2026-12-03) |
| lab-Q08 | 권한 경계 | IAM 정책 초안 작성 중(2026-12-03). `services/app-bird-2/infra/infrastructure.md` 5-1장의 같은 한계 |
| lab-Q09 | 브랜치 병합 시점 | Dockerfile 작성(2026-12-03). 처음엔 백엔드 스위치라 상용 배포가 돌았으나 lab-D014로 `pod/`에 옮겨 상용 영향 없음 |
| lab-Q10 | lab 화면 주소·색인 | 설치 순서 변경 대화(2026-12-03). `services/app-bird-2/frontend/scripts/prerender.mjs`가 주소 설정으로 canonical·sitemap을 만듦 |
| lab-Q11 | `main` 브랜치 보호가 켜져 있나 | 사전 검토(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q12 | ECR 수명 주기 규칙 | 사전 검토(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q13 | 이미지 CI 빌드 캐시 | 사전 검토(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q14 | lab CloudFront가 사용자 IP 헤더 | 사전 검토(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q15 | 사용자 `lab`이 상용 calc CloudFront를 | 사전 검토(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q16 | 파드·ALB 헬스체크 경로 | 사전 검토(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q17 | 파드 종료 때 처리 중 요청 보호 | 사전 검토(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q18 | 계산 중 파드가 죽으면 작업이 running에 멈추는  | 사전 검토(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q19 | 앱의 비용 보호 | 사전 검토(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q20 | lab DynamoDB 테이블과 첫 관리자 | 사전 검토(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q21 | arm64 이미지가 실제 노드에서 도나 | 사전 검토(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q22 | 노드그룹 EC2·ALB에 `Service` 태그가 붙나 | 사전 검토(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q23 | 파드 안 계산 동시 실행 제한 | 이미지·코드 점검(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q24 | 앱 지표(`/metrics`) | 이미지·코드 점검(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q25 | 고정한 버전을 어떻게 올리나 | 이미지·코드 점검(2026-12-03, Claude 제안, 사용자 기록 요청) |
| lab-Q26 | SQS 대기열 구현 | lab-D015 결정(2026-12-03, 사용자) |
| lab-Q24 보강 | 대기 수 지표·KEDA 증설 기준 | 사용자 대화 2026-12-03(7단계로 정함) |
