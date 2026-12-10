# app-bird-3 작업표

> 상태: **운영 문서** | 위치: `docs/services/app-bird-3/` | 상태 표시: `[ ]` 미착수 / `[~]` 진행 중 / `[x]` 완료. 절차는 `infra/runbook.md`, 검증 기준은 `prd.md` 6장.

## 0. 준비
| 상태 | 작업 | 근거 |
|---|---|---|
| [x] | 설계 문서 작성 | 이 폴더 |
| [x] | IAM 정책·그룹·사용자 `lab` 적용(루트), 허용·거부 12개 확인 PASS (2026-12-03) | lab-D013, `infra/runbook.md` 0-1장 |
| [x] | 비용 할당 태그 `Service` 활성화, 계정 전체 예산 (2026-12-03) | `infra/runbook.md` 0-2장 |
| [x] | 비용 이상 탐지 모니터(기존 모니터 사용, 2026-12-03 확인) | `infra/runbook.md` 0-2장 |
| [x] | GitHub OIDC 공급자 존재 확인(있음, 2026-12-03) | `infra/runbook.md` 0-1장 |
| [x] | app-bird-3 태그 예산(2026-12-04 완료, 월 $15, `Service=app-bird-3`). 비용 할당 태그 `Service`·`Env` 활성, `App`은 리소스 생긴 뒤 활성화 | `infra/runbook.md` 0-2장 |
| [ ] | 서울 단가·할당량 확인(할당량: 표준 vCPU 64, 2026-12-04 확인. 단가 남음) | `open-items.md` B장 |

## 1. 단계별 설치 (단계마다 수동 → 템플릿화 → 재생성 확인)
| 상태 | 단계 | 런북 |
|---|---|---|
| [x] | 1. Dockerfile·파드용 실행 파일 `services/app-bird-2/pod`(lab-D014), ECR 저장소 `app-bird-3/api`(손으로, 태그 변경 불가, 수명 주기 30개 → 이름 변경(lab-D026)으로 2026-12-04 삭제, 지금은 `app-bird-3/lab`), CI 역할 `app-bird-3-ci`·시크릿(`infra/runbook.md` 0-3장), 이미지 워크플로 첫 실행 성공(2026-12-03, 수동 실행, 약 6분, 14.98MB, 태그 `b3b5e2e`). 자동 빌드는 사용자가 꺼 둠(`LAB_IMAGE_AUTO=false`) | `infra/runbook.md` 4장 |
| [x] | 2. (2026-12-03 완료: 콘솔로 S3·CloudFront·인증서·`lab` 레코드, 화면 CI 첫 실행 1분 38초 성공, noindex·robots·WASM 형식 확인. `/api`는 5단계 전이라 502) 화면: S3, CloudFront, ACM us-east-1, `lab`, 화면 CI | `infra/runbook.md` 4장 |
| [x] | 3. VPC + EKS + 노드그룹(2026-12-04, c7g.large 1대, 실행 템플릿 v2, Pod Identity 3개) | `infra/runbook.md` 4장 |
| [x] | 4. 매니페스트 수동 적용(2026-12-04, arm64 실행·Pod Identity·`/api/health` 확인. `runAsUser: 65532` 수정) | `infra/runbook.md` 4장 |
| [x] | 5. LB Controller, ALB, `origin-lab` → `/api`(2026-12-04, `lab.nc2030.com/api/health` ok. external-dns `--aws-zone-match-parent` 수정) | `infra/runbook.md` 4장 |
| [x] | 6. ArgoCD(2026-12-04 설치, 앱 3개 Synced/Healthy. 이미지 CI 47359260067 → main 태그 `db6365c` → ArgoCD가 파드 자동 교체 확인) | `infra/runbook.md` 4장 |
| [~] | 7. 관측 | `infra/runbook.md` 4장. 설치됨: Prometheus·Grafana(12-06), Loki·Alloy·로그 S3(12-08, lab-Q40), metrics-server·KEDA(12-08, lab-Q41). MARKER 보존 확인 완료(실험 18: 끄기 유실 해결, 실험 20: 노드 충돌 유실 0). 남음: Grafana CloudWatch 대시보드(코드 12-09: 역할 app-bird-3-grafana·Pod Identity·대시보드 ConfigMap, 다음 켤 때 `up.sh --from base`로 반영 후 확인. 12-10 확인: Pod Identity·지표 조회·대시보드 정상, 로그 그룹 목록 권한 추가, check-keep에 grafana 추가), 앱 지표(Q24) |
| [~] | 8. Karpenter | `infra/runbook.md` 4장. 2026-12-08 코드 준비(lab-D033, `infra/infrastructure.md` 10-16). **2026-12-09 시험**: 선호 규칙 문제 발견·수정(실험 15), 늘리기 2 → 5파드·노드 2대(약 32초), 빈 노드·덜 쓰인 노드 정리, 스팟 회수 대신 띄우기(실험 14·16). down.sh karpenter 단계 정상(실험 17). 4코어 상한(노드 2대)에서 멈춤 확인, 5파드까지(실험 19). 6파드는 못 봄(IP 한도로 부하 줄어듦) |
| [x] | 9. 삭제 → 재생성 리허설(2026-12-04 삭제, `check-keep.sh post` 통과. **2026-12-05 재생성 완료**: 배포 키 새로 만듦(클러스터 지울 때 같이 삭제, lab-D020), `up.sh --pause` 전 단계, 스팟 `c7g.large`·ALB 전용 서브넷·앱별 비밀 헤더·external-dns 확인, `/api/health` 200·ALB 직접 차단. 문제 2개: `install.sh` 옛 파일 이름 → 수정·CI 경로 검사 추가, LBC 웹훅 인증서 어긋남 → `install.sh` 자동 맞춤(troubleshooting 15). api 파드 2개로) | `infra/runbook.md` 2장 |
