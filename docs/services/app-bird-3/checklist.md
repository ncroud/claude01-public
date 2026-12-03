# app-bird-3 작업표

> 상태: **운영 문서** | 위치: `docs/services/app-bird-3/` | 상태 표시: `[ ]` 미착수 / `[~]` 진행 중 / `[x]` 완료. 절차는 `infra/runbook.md`, 검증 기준은 `prd.md` 6장.

## 0. 준비
| 상태 | 작업 | 근거 |
|---|---|---|
| [x] | 설계 문서 작성 | 이 폴더 |
| [~] | IAM 정책 초안(`lab-operators-policy`) | lab-Q03 |
| [ ] | 루트로 정책·그룹·사용자 `lab` 적용, 확인 | `infra/runbook.md` 0-1장 |
| [ ] | 서울 단가·할당량 확인 | `open-items.md` B장 |

## 1. 단계별 설치 (단계마다 수동 → 템플릿화 → 재생성 확인)
| 상태 | 단계 | 런북 |
|---|---|---|
| [ ] | 1. ECR, Dockerfile, 이미지 push | `infra/runbook.md` 4장 |
| [ ] | 2. VPC + EKS + 노드그룹 | `infra/runbook.md` 4장 |
| [ ] | 3. 매니페스트 수동 적용 | `infra/runbook.md` 4장 |
| [ ] | 4. LB Controller, ALB, `origin-lab` | `infra/runbook.md` 4장 |
| [ ] | 5. S3 프런트, CloudFront, `lab` | `infra/runbook.md` 4장 |
| [ ] | 6. ArgoCD | `infra/runbook.md` 4장 |
| [ ] | 7. 관측 | `infra/runbook.md` 4장 |
| [ ] | 8. Karpenter | `infra/runbook.md` 4장 |
| [ ] | 9. 삭제 → 재생성 리허설 | `infra/runbook.md` 2장 |
