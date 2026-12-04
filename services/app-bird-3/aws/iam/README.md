# app-bird-3 IAM (사람 작업용 권한)

루트로 한 번 적용한다. 절차와 이유는 `docs/services/app-bird-3/infra/runbook.md` 0-1장, 범위는 `docs/services/app-bird-3/infra/infrastructure.md` 8장.

| 파일 | 내용 |
|---|---|
| `lab-operators-policy.json` | 그룹 `lab-operators`에 붙이는 고객 관리형 정책 `lab-operators-policy` |
| `ci-role-trust.json` | CI 역할 `app-bird-3-ci`의 신뢰 정책(GitHub OIDC, `claude01`의 `main`만) |
| `ci-role-policy.json` | CI 역할 인라인 정책 `app-bird-3-ci-ecr`: ECR 로그인, `app-bird-3/*` 저장소 push만 |
| `pod-lab-trust.json` | 파드 역할 `app-bird-3-lab` 신뢰 정책(EKS Pod Identity) |
| `pod-lab-policy.json` | 파드 역할 인라인 정책 `app-bird-3-lab-table`: 테이블 `app-bird-3-data`만, 앱이 쓰는 6개 동작만(계정 ID 없음) |
| `ci-role-frontend-policy.json` | CI 역할 인라인 정책 `app-bird-3-ci-frontend`: lab 프런트 버킷 목록 보기·올리기만(계정 ID 없음) |

`<ACCOUNT_ID>`는 붙여 넣을 때 계정 ID로 바꾼다(저장소에는 적지 않는다).

이름 규칙: 이 정책으로 만들 수 있는 자원은 이름이 `app-bird-3-`로 시작해야 한다(IAM 역할·정책·인스턴스 프로파일, S3 버킷, DynamoDB 테이블, ECR 저장소 `app-bird-3/…`). CloudFormation 스택은 `lab-`로 시작해야 바꾸거나 지울 수 있다.
| `pod-lbc-policy.json` | 파드 역할 `app-bird-3-lbc` 인라인 정책: AWS Load Balancer Controller 공식 정책(v3.7.1 `docs/install/iam_policy.json` 그대로). 차트를 올리면 같은 버전으로 바꾼다 |
| `pod-external-dns-policy.json` | 파드 역할 `app-bird-3-external-dns` 인라인 정책: 호스트 영역 `nc2030.com` 하나의 레코드만 바꿈 |

파드 역할 3개(`app-bird-3-lab`, `-lbc`, `-external-dns`)는 같은 신뢰 정책 `pod-lab-trust.json`(EKS Pod Identity)을 쓴다.
