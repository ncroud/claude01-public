# app-bird-3 IAM (사람 작업용 권한)

루트로 한 번 적용한다. 절차와 이유는 `docs/services/app-bird-3/infra/runbook.md` 0-1장, 범위는 `docs/services/app-bird-3/infra/infrastructure.md` 8장.

| 파일 | 내용 |
|---|---|
| `lab-operators-policy.json` | 그룹 `lab-operators`에 붙이는 고객 관리형 정책 `lab-operators-policy` |

이름 규칙: 이 정책으로 만들 수 있는 자원은 이름이 `app-bird-3-`로 시작해야 한다(IAM 역할·정책·인스턴스 프로파일, S3 버킷, DynamoDB 테이블, ECR 저장소 `app-bird-3/…`). CloudFormation 스택은 `lab-`로 시작해야 바꾸거나 지울 수 있다.
