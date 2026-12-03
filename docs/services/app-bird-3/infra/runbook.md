# app-bird-3 구성 절차

> 상태: **제안** | 위치: `docs/services/app-bird-3/infra/` | 원칙: 수동 설치 → 기록 → 템플릿화 → 삭제 → 재생성 → 같은 동작 확인. "내린다"는 클러스터 삭제(되돌릴 수 있음)인지 남겨 두는 스택 삭제(데이터 영향)인지 먼저 묻는다.

## 0. 이름·태그 규칙
- 스택: `lab-cert`(us-east-1), `lab-base`, `lab-cluster`(서울).
- 태그: `Service=app-bird-3`, `Env=lab`, `ManagedBy=cloudformation|manual|argocd`.
- 데이터 자원(S3, DynamoDB, ECR)은 `DeletionPolicy: Retain`.

## 0-1. IAM 준비 (루트, 한 번)
1. IAM → 정책 → 정책 생성 → JSON에 `services/app-bird-3/infra/iam/lab-operators-policy.json` 붙여넣기 → 이름 `lab-operators-policy`. 저장 전 정책 검사 경고를 확인한다.
2. IAM → 사용자 그룹 → `lab-operators` 생성 → 위 정책만 연결.
3. IAM → 사용자 → `lab` 생성 → 그룹 `lab-operators`에 추가 → MFA 등록(권장). CLI용 접근 키가 필요하면 이때 만들고 값은 채팅·문서에 쓰지 않는다.
4. 확인: `lab`으로 CloudShell(서울)에서 허용 6개(EKS·ECR·VPC 조회, us-east-1 CloudFormation, 버킷 목록, IAM 읽기)는 성공, 거부 6개(us-west-2, Lightsail, 상용 calc DynamoDB 테이블, Lambda, IAM 사용자 생성)는 실패하는지. 2026-12-03 전부 통과.
5. GitHub OIDC 공급자(`token.actions.githubusercontent.com`)가 이미 있는지 IAM → 자격 증명 공급자에서 확인. 없으면 루트가 만든다(CI 단계 전).

되돌리기: 사용자 → 그룹 → 정책 순서로 삭제.

## 0-2. 비용 안전망 (루트, 한 번)
1. 비용 할당 태그: 사용자 정의 탭에서 `Service` 활성화(2026-12-03 완료). 필요하면 `Env`도 활성화해 prod·lab 비용을 나눈다. 예산 필터에 나타나기까지 최대 24시간, 활성화 이후 비용만 태그로 걸러진다.
2. 계정 전체 예산 `account-total`: 범위 모든 AWS 서비스, 월별 고정(최근 월 평균 + 여유), 알림 실제 80%·100%, 예측 100%(2026-12-03 완료).
3. 비용 이상 탐지: 모니터 유형 AWS 서비스, 개별 알림, $5 이상.
4. app-bird-3 태그 예산 `app-bird-3`: 월 $15, 필터 `Service`=`app-bird-3`, 알림 실제 50%·80%·100%, 예측 100%. 태그 값이 필터에 나타나려면 태그가 붙은 자원의 비용이 먼저 집계돼야 하므로 1단계(ECR) 다음 날 만든다.
- 태그 예산만으로는 모든 비용이 잡히지 않는다(노드그룹 EC2, LB Controller가 만든 ALB, 공인 IPv4). 노드 실행 템플릿과 LB Controller 기본 태그에 `Service=app-bird-3`을 넣고, 빠진 비용은 계정 전체 예산이 잡는다.
- Budgets는 알림만 하고 몇 시간 늦다. 삭제 후 남은 자원 확인은 2장 스크립트로 한다.

## 0-3. CI 역할과 GitHub 설정 (사용자 `lab`, 한 번)
1. IAM → 역할 → 역할 생성 → **사용자 지정 신뢰 정책** → `services/app-bird-3/infra/iam/ci-role-trust.json` 붙여넣기(`<ACCOUNT_ID>` 바꿈). 신뢰 조건의 `sub`는 app-bird-2 CI 역할과 같은 형식(저장소·조직 ID 포함)이다.
2. 권한 정책은 고르지 않고 다음 → 이름 `app-bird-3-ci`, 태그 `Service=app-bird-3`, `Env=lab`, `ManagedBy=manual` → 생성.
3. 역할 → 권한 → 인라인 정책 생성 → JSON에 `services/app-bird-3/infra/iam/ci-role-policy.json`(`<ACCOUNT_ID>` 바꿈) → 이름 `app-bird-3-ci-ecr`.
4. GitHub `claude01` → Settings → Secrets and variables → Actions → **New repository secret**: 이름 `LAB_CI_ROLE_ARN`, 값 = 역할 ARN.
5. 워크플로 `.github/workflows/app-bird-3-image.yml`은 `main`에 있어야 실행된다. **기본은 자동**: `main`에서 앱 코드(`services/app-bird-2/pod/`, 그것이 쓰는 `backend/`, 설정, `services/app-bird-3/image/`)가 바뀌면 빌드한다. 수동 실행(Actions → app-bird-3-image → Run workflow)도 된다. 자동을 끄려면 같은 화면의 Variables 탭에서 저장소 변수 `LAB_IMAGE_AUTO=false`. 4번 시크릿이 없으면 빌드를 건너뛰고 알림만 남긴다.
6. 확인: 실행 요약의 이미지 주소, ECR에 커밋 7자리 태그 이미지(약 15MB, 첫 빌드 14.98MB, arm64). 실행 요약에 캐시 적중 여부가 나온다.
7. ECR 수명 주기(한 번): `services/app-bird-3/infra/ecr/README.md` — 최근 30개만 유지(lab-Q12).

## 1. 만들기
**처음 한 번 (남겨 두는 스택)**
1. `lab-cert` 배포(us-east-1) → 인증서 발급 확인
2. `lab-base` 배포 → `lab.nc2030.com` 화면(S3) 확인

**테스트할 때마다**
3. `lab-cluster` 배포 → `aws eks update-kubeconfig` → `kubectl get nodes`
4. 스크립트: ArgoCD 설치(`helm upgrade --install`) → Git 연결
5. ArgoCD 동기화 확인: LB Controller → external-dns → 앱 → 관측 → (Karpenter)
6. `origin-lab`이 새 ALB를 가리키는지, `lab.nc2030.com/api` 응답 확인

## 2. 지우기 (테스트 종료)
1. NodePool 삭제 → Karpenter EC2가 모두 종료됐는지 확인
2. Ingress 삭제 → ALB가 사라졌는지 확인
3. PVC 삭제 → EBS 볼륨이 사라졌는지 확인
4. `lab-cluster` 스택 삭제
5. 남은 과금 자원 확인: EC2, ELB, EBS, ENI, EIP(`Service=app-bird-3` 태그와 VPC 기준). 무엇이 남을 수 있는지는 `infra/infrastructure.md` 2-1장

`lab-base`·`lab-cert`는 지우지 않는다. 지울 때는 사용자 허락 후, Retain 자원(S3, DynamoDB, ECR)은 따로 판단한다.

## 3. 멱등 스크립트 규칙 (lab-D010)
```
deploy-stack.sh <스택>
  ├─ 상태 확인
  │    ROLLBACK_COMPLETE      → 지우고 다시 생성
  │    UPDATE_ROLLBACK_FAILED → 멈추고 알림(사람이 판단)
  │    *_IN_PROGRESS          → 끝날 때까지 기다림
  ├─ (선택) 드리프트 감지: block / warn / off
  ├─ 이름 고정 자원이 스택 밖에 있으면 import (lab-Q07)
  └─ aws cloudformation deploy --no-fail-on-empty-changeset
```
- 수동 설치 → CloudFormation 전환은 import로 한다(기존 자원을 새로 만들지 않고 스택에 편입).
- 클러스터 안은 `helm upgrade --install`과 ArgoCD로 멱등하게 둔다.

## 4. 단계별 수동 설치 순서
화면은 클러스터 없이도 뜨므로 먼저 만든다(사용자 2026-12-03). `/api`는 5단계 전까지 응답이 없다(안내 방식 lab-Q06).

| 단계 | 내용 | 템플릿화 |
|---|---|---|
| 1 | ECR 저장소, Dockerfile, 이미지 CI(자동/수동 선택, 0-3장) | `lab-base` 일부 |
| 2 | 화면: S3 프런트, CloudFront(`/api` 원본은 `origin-lab`으로 미리 지정), ACM us-east-1, `lab` 레코드, 화면 CI(lab 설정으로 빌드 → S3) | `lab-cert`, `lab-base` |
| 3 | VPC + EKS + 노드그룹, kubectl 접속 | `lab-base` VPC, `lab-cluster` |
| 4 | 매니페스트 `kubectl apply`, 파드 확인 | Git `k8s/` |
| 5 | LB Controller, ALB, ACM 서울, `origin-lab` → `/api` 연결 | `lab-cluster` IAM, ArgoCD |
| 6 | ArgoCD, 4~5단계를 Git 기준으로 전환 | 스크립트 |
| 7 | 관측(Prometheus, Loki→S3, Grafana+CloudWatch) | ArgoCD |
| 8 | Karpenter, 노드 증감을 관측 도구로 확인 | `lab-cluster`, ArgoCD |
| 9 | 전체 삭제 → 재생성 리허설 | `prd.md` 6장 V1·V2 |

## 5. 확인 필요
- `docs/services/app-bird-3/open-items.md` B장.

## 6. 실제 값 기록 (계정 ID·비밀값 제외)
| 항목 | 값 |
|---|---|
