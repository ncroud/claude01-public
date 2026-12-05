# 손으로 적용하는 IAM 정책 (CloudFormation 밖)

루트 또는 사용자 `lab`이 콘솔에서 한 번 적용한다. 절차와 이유는 `docs/services/app-bird-3/infra/runbook.md` 0-1·0-3장, 범위는 `infra/infrastructure.md` 8장.
`<ACCOUNT_ID>`는 붙여 넣을 때 계정 ID로 바꾼다(저장소에는 적지 않는다).

| 파일 | 내용 |
|---|---|
| `lab-operators-policy.json` | 그룹 `lab-operators`의 고객 관리형 정책 `lab-operators-policy`(사람 권한) |
| `ci-role-trust.json` | CI 역할 `app-bird-3-ci` 신뢰 정책(GitHub OIDC, `claude01`의 `main`만) |
| `ci-role-policy.json` | CI 역할 인라인 `app-bird-3-ci-ecr`: ECR 로그인, `app-bird-3/*` push만 |
| `ci-role-frontend-policy.json` | CI 역할 인라인 `app-bird-3-ci-frontend`: lab 프런트 버킷 목록·올리기만 |
| `pod-lab-policy.json` | (기록) 손 시절 파드 역할 `app-bird-3-lab` 테이블 정책. 이제 `aws/cfn/app.yaml`이 만든다 |

이름 규칙: 이 정책으로 만들 수 있는 자원은 이름이 `app-bird-3-`로 시작해야 한다(IAM 역할·정책, S3, DynamoDB, ECR `app-bird-3/…`).
