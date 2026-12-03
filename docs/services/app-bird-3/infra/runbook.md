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
4. 확인: `lab`으로 로그인해 `aws sts get-caller-identity`, `aws eks list-clusters`, `aws ecr describe-repositories`가 되는지. Lightsail 화면이 거부되는지.
5. GitHub OIDC 공급자(`token.actions.githubusercontent.com`)가 이미 있는지 IAM → 자격 증명 공급자에서 확인. 없으면 루트가 만든다(CI 단계 전).

되돌리기: 사용자 → 그룹 → 정책 순서로 삭제.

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
| 단계 | 내용 | 템플릿화 |
|---|---|---|
| 1 | ECR, Dockerfile, 이미지 빌드·push | `lab-base` 일부 |
| 2 | VPC + EKS + 노드그룹, kubectl 접속 | `lab-base` VPC, `lab-cluster` |
| 3 | 매니페스트 `kubectl apply`, 파드 확인 | Git `k8s/` |
| 4 | LB Controller, ALB, ACM 서울, `origin-lab` | `lab-cluster` IAM, ArgoCD |
| 5 | S3 프런트, CloudFront, ACM us-east-1, `lab` 레코드 | `lab-cert`, `lab-base` |
| 6 | ArgoCD, 3~4단계를 Git 기준으로 전환 | 스크립트 |
| 7 | 관측(Prometheus, Loki→S3, Grafana+CloudWatch) | ArgoCD |
| 8 | Karpenter, 노드 증감을 관측 도구로 확인 | `lab-cluster`, ArgoCD |
| 9 | 전체 삭제 → 재생성 리허설 | `prd.md` 6장 V1·V2 |

## 5. 확인 필요
- `docs/services/app-bird-3/open-items.md` B장.

## 6. 실제 값 기록 (계정 ID·비밀값 제외)
| 항목 | 값 |
|---|---|
