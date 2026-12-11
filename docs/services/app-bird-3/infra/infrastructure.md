# app-bird-3 인프라 (infra)

> 상태: **제안** | 위치: `docs/services/app-bird-3/infra/` | 요구·설정값·검증은 `prd.md`, 결정은 `decisions.md`, 절차는 `infra/runbook.md`. 금액은 서울 기준 근사치이며 도입 전 Pricing Calculator로 확인한다.

## 1. 전체 구성
```
사용자 ── https://lab.nc2030.com
            │
[VPC 밖: AWS 관리 서비스]
  Route 53   lab → CloudFront / origin-lab → ALB (external-dns가 재생성 때 갱신)
  CloudFront (ACM us-east-1)
    ├─ 기본    → S3 프런트 (OAC)
    └─ /api/* → origin-lab.nc2030.com ─┐
  ECR · DynamoDB(lab) · S3 로그          │
  EKS 컨트롤 플레인 (AWS 관리 VPC)        │
            │ ENI                       │
[우리 VPC: 서울, 가용 영역 2개, public subnet, NAT 없음]
  ALB (ACM 서울, 보안 그룹 = CloudFront 접두사 목록) ◄┘
   └ 노드(EC2) ─ api 파드 · LB Controller · external-dns · ArgoCD · 관측 · (Karpenter)
  Internet Gateway, S3·DynamoDB 게이트웨이 엔드포인트(무료)
```
- CloudFront·S3·ECR·DynamoDB·Route 53은 VPC 밖이다. ALB와 노드·파드는 우리 VPC 안이다.
- EKS 컨트롤 플레인은 AWS가 관리하는 VPC에서 돌고, ENI로 우리 서브넷의 노드와 통신한다.
- `origin-lab`은 사용자에게 보이지 않는 내부 이름이다. CloudFront 원본 설정을 한 번 만들고 바꾸지 않기 위해, 그리고 CloudFront → ALB 구간 HTTPS 인증서를 받기 위해 둔다.

## 2. 스택 분리 (lab-D008)
> **이 장(2, 2-1)은 처음 계획(2026-12-03, 앱 1개)이다. 지금 스택·역할 위치는 10-2장**이 기준이다. 달라진 것: 스택 이름은 `app-bird-3-*`, 역할(클러스터·노드·LBC·external-dns·Loki·Karpenter)은 base 스택(유지), cluster 스택은 Pod Identity **연결**만, CI 역할 `app-bird-3-ci`는 손으로(runbook 0-3), Grafana 비밀번호는 `install.sh`가 무작위로 만듦(SSM 아님), Karpenter SQS·EventBridge는 안 씀(lab-D033), EKS 로그 그룹은 만들지 않음(`check-keep`이 "없거나 보존 기간 있음"을 확인).

| 스택 | 리전 | 내용 | 수명 |
|---|---|---|---|
| `lab-cert` | us-east-1 | CloudFront용 ACM(`lab.nc2030.com`) | 남겨 둠 |
| `lab-base` | 서울 | VPC·서브넷·IGW·게이트웨이 엔드포인트, ECR, SQS 작업 큐·DLQ(4-1장), S3 프런트, S3 로그(수명 주기), DynamoDB(lab, TTL), CloudFront, Route 53 `lab` 레코드, ACM 서울(`origin-lab`), CI용 OIDC 역할 | 남겨 둠. 데이터 자원 `DeletionPolicy: Retain` |
| `lab-cluster` | 서울 | EKS, 관리형 노드그룹, 클러스터·노드 IAM, Pod Identity 역할(앱, LB Controller, external-dns, Loki, Grafana), (Karpenter용 SQS·EventBridge) | **테스트 때마다 만들고 지움** |

### 2-1. 누가 만드나 (처음 계획 기준, 지금은 10-2장)
CloudFormation은 AWS 자원만 만든다. 학습 원칙상 2-1-3·2-1-4도 처음 한 번은 손으로 만든 뒤 템플릿으로 옮긴다(`infra/runbook.md` 3장).

**2-1-1. 손으로, 한 번 (루트)**
| 항목 | 손으로 하는 이유 |
|---|---|
| IAM 사용자 `lab`, 그룹, 정책, MFA, 접근 키 | CloudFormation을 실행할 권한 자체(8장) |
| GitHub OIDC 공급자 | 계정 공용 자원, `lab`에게는 거부 |
| Budgets 예산, 비용 할당 태그 활성화 | 루트 작업 |
| 할당량 증설(GPU 등) | AWS 승인 필요 |
| Route 53 호스팅 영역 `nc2030.com` | 이미 있음. `stock`이 있어 CloudFormation이 소유하지 않는다(읽기만) |

**2-1-2. 손으로, 한 번 (사용자 `lab`)**
| 항목 | 손으로 하는 이유 |
|---|---|
| ArgoCD가 Git을 읽을 자격 증명 | `claude01`이 비공개 저장소. 값은 SSM SecureString에 한 번 넣고 스크립트가 읽는다. Git에 두지 않는다 |
| GitHub 저장소 변수·시크릿(CI 역할 ARN 등) | GitHub 쪽 설정 |
| 앱 첫 관리자 등록(`services/app-bird-2/scripts/admin-set.py`) | DynamoDB가 남겨 두는 스택이라 한 번 |
| Grafana 관리자 비밀번호 | SSM SecureString에 한 번 |
| us-east-1 인증서 ARN을 `lab-base` 파라미터로 전달 | 스택 출력값은 리전을 넘어 참조할 수 없다. 스크립트로 자동화 가능 |

**2-1-3. CloudFormation, 한 번 만들고 남겨 둠**: `lab-cert`, `lab-base`(위 표). 인증서 DNS 검증 레코드는 호스팅 영역 ID를 주면 자동. EKS 컨트롤 플레인 로그 그룹도 `lab-base`에서 보관 기간을 정해 미리 만든다(EKS가 만들면 보관 기간 없이 쌓이고 클러스터를 지워도 남는다).

**2-1-4. CloudFormation, 테스트할 때마다**: `lab-cluster`. EKS, 관리형 노드그룹, 클러스터·노드 IAM, EKS 애드온(vpc-cni, coredns, kube-proxy, pod-identity-agent), Pod Identity 역할과 연결, access entry(`lab` 관리자), Karpenter용 SQS·EventBridge.

**2-1-5. 스크립트 (자동, CloudFormation 아님)**: kubeconfig 설정, ArgoCD 설치(`helm upgrade --install`)와 SSM의 Git 자격 증명으로 저장소 연결, 삭제 전 정리(NodePool·Ingress·PVC 삭제와 확인).

**2-1-6. ArgoCD (Git)**: LB Controller, external-dns, 앱(Deployment, Service, Ingress, ConfigMap), 관측 도구, Karpenter(Helm, NodePool, EC2NodeClass). 3장.

**2-1-7. CI**: 이미지 빌드 → ECR push, 프런트 빌드 → S3 업로드, 매니페스트 이미지 태그 커밋. 5장.

**2-1-8. 아무도 직접 만들지 않지만 생기는 것 (스택을 지워도 남을 수 있음)**
| 자원 | 만드는 주체 | 남으면 | 지울 때 |
|---|---|---|---|
| ALB, 대상 그룹, 보안 그룹 | LB Controller(Ingress) | ALB 과금, VPC 정리 실패 | Ingress 삭제 → 사라짐 확인 |
| Karpenter EC2 | Karpenter(NodePool) | EC2 과금 | NodePool 삭제 → 종료 확인 |
| EBS 볼륨 | PVC(관측 도구가 쓸 경우) | 볼륨 과금 | PVC 삭제 → 볼륨 삭제 확인(StorageClass 회수 정책 Delete) |
| `origin-lab` 레코드 값, 소유 표시 TXT | external-dns | 과금 없음 | 남겨 둠, 다음 생성 때 갱신 |
| 이미지 | CI | 저장 과금 | ECR 수명 주기 규칙 |

```
한 번:      [2-1-1 루트] → [2-1-2 lab] → [2-1-3 CFN 남겨 둠]
테스트마다: [2-1-4 CFN 클러스터] → [2-1-5 스크립트] → [2-1-6 ArgoCD] → 2-1-8이 저절로 생김
            [2-1-7 CI]는 클러스터와 상관없이 항상
지울 때:    [2-1-5 스크립트로 2-1-8 정리·확인] → [2-1-4 스택 삭제]
```

클러스터가 꺼져 있으면 화면(S3)은 뜨고 `/api`는 원본 연결 실패가 난다. 안내 방식은 lab-Q06.

## 3. 클러스터 안 (lab-D009)
```
스크립트(손으로 1회): ArgoCD 설치 → Git 연결
ArgoCD가 Git에서:   LB Controller, external-dns → 앱 → 관측 → Karpenter
```
- CloudFormation은 AWS 자원만, 클러스터 안 자원은 ArgoCD가 맡는다. CloudFormation에는 Helm 설치 기능이 없고 ArgoCD는 클러스터가 생긴 뒤에만 설치할 수 있기 때문이다.
- 순서가 필요한 곳은 ArgoCD sync wave로 정한다(예: Prometheus Operator CRD 먼저).
- 파드가 쓰는 AWS 권한(Pod Identity 역할)은 `lab-cluster` 스택이 먼저 만든다.

**ArgoCD 구조: ApplicationSet(app-of-apps 아님, 2026-12-09 사용자 확인)**
- `cluster/argocd/install.sh`가 ArgoCD 설치 뒤 `projects.yaml`(AppProject)·`appset-platform.yaml`·`appset-apps.yaml`을 직접 `kubectl apply`. `appset-apps.yaml`은 apply 전에 `sed`로 `__REGISTRY__`(ECR 주소)·`__ORIGIN_SECRETS__`(앱별 CloudFront 비밀 헤더 위치)를 채움.
- `appset-platform.yaml`: Git의 `cluster/platform/*/component.yaml`마다 Application 하나(부품). `appset-apps.yaml`: `cluster/apps/*/app.yaml`마다 Application 하나(앱). 새 부품·앱은 폴더와 설정 파일 하나만 추가.

| | ApplicationSet(지금) | app-of-apps |
|---|---|---|
| Application 만드는 쪽 | Git 파일을 찾아 같은 틀(템플릿)로 자동 생성 | 사람이 Application YAML을 하나씩 작성, 부모 Application이 그 폴더를 동기화 |
| 새 부품 추가 | 폴더 + 짧은 설정 파일 | Application YAML 전체 |
| 공통 설정 변경 | 템플릿 한 곳 | 자식 YAML 전부 |
| 부품마다 다르게 | 템플릿 조건(예: `manifests: true` templatePatch) | 각 YAML을 자유롭게 |
| 맨 위 관리 | ApplicationSet은 `install.sh`가 apply → **ArgoCD가 Git에서 자동 반영하지 않음** | 부모까지 Git에서 동기화 |

- **판단(사용자 2026-12-09 동의): ApplicationSet 유지.** 부품·앱이 같은 틀이라 찍어내기가 맞고(app-of-apps면 비슷한 YAML 11개를 손으로 맞춰야 해 lab-D032 값 일치와 반대), 켤 때마다 새로 설치하므로 ApplicationSet 반영이 늦어지는 일이 없다.
- **부모(루트) Application을 더하면**(섞는 방식, 예상 작업 코드 1~2시간 + 클러스터 시험 1번):
  1. `cluster/argocd/root.yaml`(Application 하나, 대상 폴더 `cluster/argocd/managed/`에 `projects.yaml`·ApplicationSet 2개를 옮김, 자기 프로젝트 `root`) → `install.sh`는 이것만 apply
  2. Git에 둘 수 없는 값(ECR 주소, 앱별 비밀 헤더)은 `install.sh`가 ArgoCD 클러스터 등록 Secret(`in-cluster`)의 주석으로 넣음
  3. `appset-apps.yaml`은 `sed` 치환 대신 matrix 생성기(clusters × git)로 그 주석을 읽음(`{{ index .metadata.annotations "app-bird-3/registry" }}`)
  4. `down.sh` apps 단계: 루트가 selfHeal로 ApplicationSet을 바로 다시 만드므로 루트부터 정리
  - 비밀 노출은 지금과 같음(지금은 클러스터 안 ApplicationSet 객체, 바꾸면 클러스터 Secret).
- **얼마나 자주 바뀌나(Git 이력, 12-04~12-09)**: `projects.yaml` 6번(새 부품마다 네임스페이스·차트 저장소 허용), `appset-platform.yaml` 3번, `appset-apps.yaml` 4번(12-05 이후 0번). 부품·앱 폴더는 45번이지만 이미 Git에서 자동 반영. 운영 단계에서는 새 부품을 넣을 때만 바뀜.
- **결론(사용자 2026-12-09)**: 부모 Application은 **우선순위 낮음**(이월). 바뀔 때 `install.sh` 해당 부분 재실행으로 충분하고 이력은 Git에 남음. 진짜 위험은 "고치고 apply를 잊는 것" → 필요해지면 먼저 **Git = 클러스터 비교 검사**(ApplicationSet·AppProject, lab-D032 방식)를 넣는다. GitHub Actions 이전(10-7)과는 서로 독립.

**Git 폴더와 ArgoCD가 보는 것(2026-12-09)**
| Git | ArgoCD에서 | 비고 |
|---|---|---|
| `cluster/platform/<부품>/`(`component.yaml` + `values.yaml`) | Application `<부품>` 하나(폴더 이름 = Application 이름) | 차트 내용은 외부 저장소, Git에는 버전만 고정 |
| `cluster/platform/karpenter/manifests/` | 같은 Application에 출처 추가 | `config.py gen`이 만든 결과도 커밋 |
| `cluster/apps/<앱>/`(`kustomization.yaml` → `base/`·`ingress/`) | Application `<앱>` 하나 | `settings.lab.json`은 `make-settings.sh` 결과를 커밋 |
| `cluster/argocd/` | 보지 않음(`install.sh`가 켤 때 apply) | ECR 주소·비밀 헤더는 켤 때 계정·SSM에서 채움 |
| `cluster/tools/` | 보지 않음 | 사람·CI용 스크립트 |
| `cluster/` 밖(`aws/cfn`, `settings.yaml`, `ops/`, `build/`) | 보지 않음 | AWS 자원은 `up.sh`·CloudFormation, 이미지·설정은 CI |
- 정리: 클러스터 안에서 도는 것은 `cluster/platform`·`cluster/apps` 폴더와 거의 1:1. Git과 다르게 들어가는 곳은 켤 때 apply하는 `cluster/argocd/`와 비밀이라 Git에 없는 값 두 개뿐. 원본에서 만든 파일은 결과도 커밋하고 `check`·CI가 같은지 확인.

## 4. 앱 교체 (lab-D001)
| 구분 | 항목 | 앱을 바꿀 때 |
|---|---|---|
| 플랫폼 | VPC, EKS, 노드, Karpenter, ArgoCD, LB Controller, 관측, CloudFront, 도메인 | 그대로 |
| 앱 | 이미지, 포트, 헬스체크, ConfigMap, 프런트 S3 내용 | 앱 선언 파일만 교체 |
| 앱마다 다름 | 데이터 저장소, 파드 IAM 권한 | `needs`에 따라 스택에 추가 |

app-bird-2를 가져올 때:
- **이미지**: `services/app-bird-3/build/image/Dockerfile`(ignore는 옆의 `Dockerfile.dockerignore`). 포장 방법은 app-bird-3에, 앱 소스는 빌드 컨텍스트 `services/app-bird-2`에 둔다. 앱을 바꾸면 워크플로의 `APP_DIR`과 경로 필터만 바꾼다. `Dockerfile`만 바뀌면 상용 배포는 돌지 않는다. 빌드 단계는 빌드하는 컴퓨터 아키텍처에서 돌고 대상(arm64·amd64)으로 교차 컴파일한다. 실행 이미지는 distroless(nonroot), **14.98MB**(ECR, 첫 CI 빌드 2026-12-03). OCI 라벨로 출처와 커밋(`org.opencontainers.image.revision`)을 남긴다. 같은 코드의 Lambda zip 배포(상용 calc)와는 상관없다.
  ```
  cd services/app-bird-2
  docker buildx build --platform linux/arm64 --build-arg COMMIT=$(git rev-parse --short HEAD) -t app-bird-2-api .
  ```
- **버전 고정**: 같은 커밋이면 언제 빌드해도 같은 이미지가 나오게 한다(재현성 원칙).
  | 대상 | 고정 방법 |
  |---|---|
  | 빌드 기반 이미지 | `rust:1.97.0-bookworm@sha256:8fa55b2f…` (태그 + 다이제스트) |
  | 실행 기반 이미지 | `gcr.io/distroless/cc-debian12:nonroot@sha256:9dac0a79…` |
  | 교차 컴파일러(apt) | `gcc-…-linux-gnu=4:12.2.0-3`, `libc6-dev-…-cross=2.36-8cross1` |
  | Rust 버전 | `services/app-bird-2/backend/rust-toolchain.toml` (1.97.0) |
  | 크레이트 | `Cargo.lock` + `--locked` |
  | CI BuildKit | `moby/buildkit:v0.35.1@sha256:baf6138e…` |
  | CI 액션 | 커밋 SHA로 고정(기존 app-bird-2 워크플로와 같은 방식) |
  - 태그만 쓰면 같은 태그에 새 이미지가 올라올 수 있어 다이제스트를 함께 적는다. 올릴 때는 새 다이제스트로 바꾸고 다시 빌드·시험한다.
  - 확인(2026-12-03): 고정한 Dockerfile로 arm64·amd64 빌드 성공, amd64 실행 확인. arm64 컴퓨터에서 amd64를 만드는 경로(`gcc-x86-64-linux-gnu`)는 시험하지 못했다.
- **파드용 실행 파일**(lab-D014): `services/app-bird-2/pod/`. 상용 Lambda용 `backend/`는 손대지 않고, 별도 Cargo 작업공간에서 `backend/`의 `api`·`common` 라이브러리(라우터, App, 작업 실행)를 그대로 쓴다. `backend/` 밖이라 app-bird-2 배포 워크플로(`backend/**`)가 돌지 않는다. 크레이트 버전은 `pod/Cargo.lock`, Rust는 `pod/rust-toolchain.toml`로 backend와 같게 고정. 파드 운영에 필요한 것만 더한다.
  | 기능 | 동작 | 설정(환경 변수) |
  |---|---|---|
  | 동기 계산 동시 제한 | `/api/prime/*`(예상 50초 이하 계산)를 동시에 M개만. 넘으면 바로 503 `busy`(줄 세우지 않음). Lambda는 함수 동시성이 막았지만 파드는 없으면 몰릴 때 메모리 초과로 죽는다 | `POD_MAX_SYNC`(기본 1) |
  | 비동기 계산 동시 제한 | 동시에 N개만 계산하고 나머지는 대기(queued). 대기열이 차면 `POST /api/jobs`가 503 `busy` | `POD_MAX_JOBS`(기본 1), `POD_MAX_QUEUE`(기본 3) |
  | 정상 종료 | SIGTERM을 받으면 새 연결을 닫고 대기 작업은 실패(`shutdown`)로 기록, 실행 중인 계산은 끝날 때까지 기다린 뒤 종료 | `POD_DRAIN_SECONDS`(기본 `job.maxSeconds`+20 = 320) |
  | 멈춘 작업 정리 | 작업 조회 때 running이 시작 뒤 `maxSeconds`+60초(360초), queued가 생성 뒤 그 ×(대기열 차례+1)초(기본 360×4 = 24분)를 넘으면 실패(`interrupted`)로 바꿈(파드가 죽어 남은 작업) | 위 값에서 계산 |
  | `GET /api/health` | DB를 부르지 않음. 정상 200, 종료 중 503 | — |
  - 계산은 요청 처리 스레드가 아니라 blocking 스레드에서 돈다.
  - 매니페스트(4단계): `terminationGracePeriodSeconds: 330`(POD_DRAIN_SECONDS보다 크게), `lifecycle.preStop.sleep` 10초(ALB에서 빠질 시간), readiness는 `/api/health`, liveness는 포트, failureThreshold readiness 1, liveness 3(사용자 2026-12-04).
- **메모리 측정(2026-12-03, x86, 개발 모드)**: 가장 무거운 계산 `primeCount` 0~10^14 하나에 약 **150MB**·45초, `primeList`(폭 10^7) 약 13MB·0.5초, 대기 중 약 10MB. 동시 실행 수에 비례한다(4개 611MB). 파드 실행 파일로 4개를 N=2로 넣으면 최대 316MB, 2개씩 차례로 88초. **파드 크기**(사용자 2026-12-03): 기본값 동기 1 + 비동기 1(계산 동시 2), 대기 3 → 매니페스트 CPU 요청 1.5 / 상한 2(**노드 `c7g.large` 2 vCPU에 1개**, 사용자 2026-12-03), 메모리 **330Mi**(사용자 2026-12-04, 최악: 동기 150MB + 비동기 150MB + 기본 10MB ≈ 310MB, 여유 약 35MB. 넘으면 파드가 강제 종료(OOMKilled)되고 진행 중 계산이 실패). 동시 수를 바꾸면 CPU(계산 하나가 코어 1개)와 메모리(하나 최대 약 150MB)를 같이 바꾼다. CPU가 모자라면 동기 계산이 느려져 CloudFront 원본 제한 시간(60초)에 걸린다. 더 받으려면 파드 수를 늘린다(HPA → Karpenter).
- **노드 기준: `c7g.large`**(Graviton3 계산형, 2 vCPU·4GB, arm64, 사용자 2026-12-03, lab-Q04)
  | 항목 | 값 |
  |---|---|
  | 앱이 쓸 수 있는 CPU | 2 − 쿠버네티스 예약(약 0.07) − 시스템 파드(aws-node·kube-proxy·pod-identity-agent 등 약 0.15~0.2) ≈ **1.7** |
  | 앱 파드 | (2026-12-03) CPU 요청 1.5 / 상한 2, 메모리 330Mi → 노드 1대에 1개. **2026-12-06 확정으로 바뀜**: 동기 3·비동기 1·대기 1, CPU 요청 700m / 상한 2, 메모리 550Mi → 노드 1대에 2개(10-13장) |
  | 3~6단계 | (처음 계획) 관리형 노드그룹 `c7g.large` **2대**. 실제로는 1대로 시작(2026-12-04) |
  | 7단계 이후 | ArgoCD(약 1GB), Prometheus·Loki·Grafana(합쳐 수 GB)는 4GB 노드에 빠듯하다. 관측용 `m7g.large`(8GB) 1대를 더하거나 8단계 Karpenter가 고르게 한다 |
  | **현재(2026-12-08)** | 관리 노드 t4g.medium 스팟 1대(ArgoCD·LBC·external-dns·관측·KEDA·Karpenter, 실측 1,525MiB/약 3.3GiB) + 앱 노드 c7g.large 스팟 1대(파드 2개) + Karpenter 앱 노드 최대 2대(lab-D033) |
  - `t4g`(버스트형)는 쓰지 않는다: 계산이 CPU를 계속 쓰면 크레딧이 바닥나 기본 성능(20%대)으로 묶이거나, 무제한 모드면 추가 요금이 붙는다.
  - 파드 동시 수를 바꾸면 이 표를 같이 고친다(계산 하나 = 코어 1개, 최대 약 150MB).
- **설정(lab 덮어쓰기, 사용자 2026-12-03)**: app-bird-2 설정을 복사하지 않고 **lab에서 다른 값만** `services/app-bird-3/build/config/lab-overrides.yaml`에 적는다. `services/app-bird-3/build/config/apply_overrides.py`가 설정 도구가 만든 `settings.json`(과 브라우저용 `config.json`)에 그 값만 덮어쓴다. 없는 경로나 형식이 다른 값이면 멈춘다(오타 방지). 화면과 백엔드가 같은 파일을 쓴다.
  | 값 | 상용 | lab | 이유 |
  |---|---|---|---|
  | `service.origin` | `https://calc.nc2030.com` | `https://lab.nc2030.com` | 대표 주소·sitemap, 로그인 출처 확인 |
  | `service.tableName` | `prod-app-bird-2-data` | `app-bird-3-data` | lab DynamoDB(IAM 이름 규칙) |
  | `guard.stopStage` | `cloudfront` | `off` | 자동 차단이 Lambda 요청 수 기준이고 CloudFront 차단은 상용 배포용 |
  | `seo.siteName` | `calc.nc2030.com 수학 도구` | `lab.nc2030.com 수학 도구(실습)` | 검색·공유 미리보기 이름 |
  | `limits.dailyGbSeconds` | 5000 | **50000**(10배) | EKS는 노드 시간 과금. 비용은 Karpenter CPU 상한·KEDA 최대가 막음. 한도는 넉넉히 두되 남김(하루 약 2,600건 × 19초, lab-D034) |
  | `limits.ipPerMinute` | 30 | **600** | 한 IP(CloudShell)에서 하는 부하 시험이 429에 막히지 않게(실험 19, lab-D034 보충). 운영이면 30으로 되돌림(11장) |
  | `costCap.price.lambdaGbSecond`·`lambdaRequest` | 0.0000133334·0.0000002 | 0·0 | EKS에는 Lambda 요금이 없음 → 비용 상한은 DynamoDB·CloudFront 실제 비용만 셈(lab-D034) |
  - 화면: `services/app-bird-3/build/frontend/build.sh`가 준비(설정 생성) → 덮어쓰기 → app-bird-2 `package.json` build의 나머지 단계 순서로 빌드한다(그대로 `npm run build`를 쓰면 처음에 설정을 다시 만들어 덮어쓴 값이 사라진다). 그 뒤 robots.txt `Disallow: /`, sitemap 제거, 상용 사이트 소유 확인 파일(google·naver) 제거, 모든 화면에 `noindex`. 상용 주소(URL 형태)가 남으면 멈춘다. 화면 위 로고 글자와 아래 저작권 줄의 `calc.nc2030.com`은 app-bird-2 코드(`App.tsx`)에 고정된 글자라 남는다.
  - 백엔드(4단계): 이미지 안 `/app/settings.json`은 상용 기본값이다. 같은 덮어쓰기를 적용한 settings.json을 ConfigMap으로 마운트하고 `SETTINGS_PATH`로 가리킨다.
  - 확인(2026-12-03, 로컬): lab 화면 빌드 성공(11초, npm ci 뒤), 주소 24곳 모두 lab, 화면 8개 noindex. 덮어쓰기 오류 검사(없는 키, 형식 다름) 동작.
  - 덮어쓴 값은 설정 도구의 범위 검사를 거치지 않는다. 값이 허용 범위 밖이면 앱이 시작할 때 실패한다.
- **확인(2026-12-03, 이 세션)**: arm64·amd64 이미지 빌드 성공. amd64 이미지를 DynamoDB Local과 함께 일반 모드(당시 `backend/api`에 넣었던 스위치, 지금은 `pod/`로 옮김)로 실행해 동기 계산, 비동기 작업 생성·완료·결과 저장(DynamoDB)을 확인했다. 가장 넓은 목록 작업(폭 10^7, 0.34초) 중에도 다른 요청은 26~39ms로 응답했다. arm64 이미지 실행은 이 세션에서 하지 못했다(실제 노드에서 확인).
- 아직 안 한 것: worker를 별도 파드로 분리(4-1의 SQS로 길이 열림).

### 4-1. 작업 대기열: SQS (lab-D015)
지금 `pod/`의 대기열은 작업을 받은 파드의 메모리에 있어 **작업이 그 파드에 고정**된다. 파드가 죽으면 다른 파드가 이어받지 못하고, 종료 때 대기열을 비우느라 오래 기다려야 한다. 이를 SQS 공유 대기열로 바꾼다(사용자 2026-12-03). **구현은 보류**(사용자 2026-12-03): 8단계(Karpenter·스팟·KEDA) 때 한다(lab-Q26). 그 전까지는 `pod/`의 메모리 대기열을 쓴다.

```
POST /api/jobs → 파드: DynamoDB에 작업 저장(queued) → SQS에 작업 ID 보내기 (실패하면 작업 삭제 후 오류)
파드들(각자 long polling) → 한 메시지는 한 파드만 받음(숨김 시간)
  → 상태를 조건부로 queued→running(성공한 파드만 계산) → 계산 중 숨김 시간 연장
  → 결과를 DynamoDB에 저장 → 그 뒤에 메시지 삭제
  죽으면 → 숨김 시간 뒤 다른 파드가 받음 → 2번 받아도 실패면 DLQ → 작업 실패 기록
```

**왜 SQS인가**(비교: Kafka, DynamoDB를 대기열로)
| | SQS | DynamoDB를 대기열로 | Kafka |
|---|---|---|---|
| 본질 | 작업 대기열 | 데이터베이스 | 이벤트 기록 스트림 |
| 한 작업을 한 파드에만, 죽으면 다시 | 기본 제공(숨김 시간) | 직접 구현(조건부 쓰기, 하트비트) | 파티션 단위 배정, 메시지별 재시도는 직접 |
| 재시도 제한·실패 보관 | 기본 제공(DLQ) | 직접 구현 | 직접 구현 |
| 대기 비용(lab) | 0원(요청당, 월 100만 건 무료) | 0원 | MSK 월 수십~수백 달러, 또는 클러스터 안 메모리 1~2GB |
| 재현성 | CloudFormation 몇 줄 | — | 브로커 운영 |
- Kafka는 "일어난 일을 여러 곳이 각자 읽는" 용도. 다룬다면 관측 단계의 로그·이벤트 흐름에서(9장 확장 자리).
- KEDA로 대기열 길이에 따라 파드 수를 늘리는 실습, GPU·STT/TTS 작업자에도 같은 구조를 쓴다.

**큐 설정(제안)**
| 항목 | 값 | 이유 |
|---|---|---|
| 종류 | 일반(Standard) | 순서 불필요. 중복은 앱이 멱등하게 처리(아래 표) |
| 이름 | `app-bird-3-jobs`, `app-bird-3-jobs-dlq` | IAM 이름 규칙(`app-bird-3-`) |
| 위치 | `lab-base`(남겨 둠) | 무료이고 클러스터를 지워도 남은 작업을 잃지 않음 |
| 숨김 시간 | 360초(최대 계산 300초 + 여유), 계산 중 연장 | 처리 중 다른 파드가 같은 작업을 받지 않게 |
| 최대 받은 횟수 | 2 → DLQ | 파드를 죽이는 작업(메모리 초과)이 계속 돌지 않게 |
| 보관 기간 | 본 큐 4일, DLQ 14일 | 확인할 시간 |
| 받기 | long polling 20초 | 빈 요청 비용·지연 줄임 |
| 암호화 | SSE-SQS(무료) | 기본 보호 |
| 태그 | `Service=app-bird-3`, `Env=lab` | 비용 추적 |
- 권한: 앱 Pod Identity 역할에 두 큐의 `SendMessage`, `ReceiveMessage`, `DeleteMessage`, `ChangeMessageVisibility`, `GetQueueAttributes`. 사용자 `lab`은 정책상 SQS를 만들 수 있다.

**중복·유실 위험과 막는 방법**
| # | 위험 | 결과 | 막는 방법 |
|---|---|---|---|
| 1 | DynamoDB 저장 뒤 SQS 보내기 실패 | 작업이 queued로 남음(유실) | 보내기 실패면 작업 삭제 후 오류(지금 코드와 같음). 그 사이 파드가 죽는 드문 경우는 오래된 queued 정리 |
| 2 | 계산이 숨김 시간보다 김 | 다른 파드가 동시에 계산(중복) | 숨김 360초 + 계산 중 연장(`ChangeMessageVisibility`, 하트비트 역할) |
| 3 | 결과 저장 전에 메시지 삭제(코드 실수) | 파드가 죽으면 유실 | 결과 저장 뒤에만 삭제. 테스트로 고정 |
| 4 | 같은 메시지가 두 번 전달(최소 한 번 전달) | 중복 계산 | 조건부 상태 변경: queued→running에 성공한 파드만 계산, done이면 메시지만 삭제. 결과는 같은 자리에 덮어써 안전 |
| 5 | 파드가 죽어 running인 채 다시 전달 | 이어받지 못함 | 받은 횟수(`ApproximateReceiveCount`) 2 이상이면 running이어도 다시 맡음 |
| 6 | 계속 죽이는 작업 | 파드가 차례로 죽음 | 최대 2번 → DLQ. 마지막 시도 실패는 앱이, 크래시는 DLQ 처리에서 작업 실패 기록 |
| 7 | DLQ 방치 | 사용자가 계속 대기 | DLQ 메시지는 작업 실패로 기록, DLQ 길이 경보(7단계) |
| 8 | 보관 기간 만료 | 메시지 삭제 | 4일. 파드 0개 동안 쌓인 작업은 사용자 쪽에서 시간 초과 처리 |
- FIFO 큐도 끝에서 끝까지 정확히 한 번은 아니다(지우기 직전에 죽으면 재전달). 그래서 일반 큐 + 멱등 처리.

**바뀌는 것(lab-D014의 `pod/` 기준)**
- 메모리 대기열(`pool.rs`)과 시간 추정 규칙(`stale.rs`)은 SQS 받기 반복문과 위 규칙으로 바꾼다. 동시 실행 제한 `POD_MAX_JOBS`는 그대로(한 번에 받는 메시지 수), `POD_MAX_QUEUE`는 필요 없어진다.
- 종료: SIGTERM이면 새 메시지를 받지 않고, 실행 중인 계산만 끝낸다. 대기열은 SQS에 남아 다른 파드가 가져가므로 종료 대기는 최대 계산 시간(300초)이면 된다(유예 330초).
- 개발·시험(`CALC_DEV=1`)은 SQS 없이 메모리 대기열로 돈다.

**추가 최적화 검토(2026-12-06, 10-13장 확정값 기준, 구현은 8단계)**
| # | 내용 | 효과 |
|---|---|---|
| 1 | **바로 계산(API) 파드와 작업자(worker) Deployment 분리** — 작업자는 SQS에서 꺼내 감 | 같은 코어를 다투지 않음: 바로 계산 최악 배수 (3+1)×2÷2=4배 → 3×2÷2=**3배** → `api.timeoutSec` 35 → 약 45 가능. 작업은 느려지지 않아 "멈춘 작업" 규칙 초과 위험 사라짐. 메모리 API 약 350Mi(81MB×3)·작업자 약 256Mi(160MB) |
| 2 | 작업 접수 = SQS에 넣기 | `POD_MAX_QUEUE`·작업 접수 503 사라짐. 파드가 끝나도 작업은 큐에 남아 다른 작업자가 처리 → "받은 건 처리"가 작업에도 성립 |
| 3 | 스팟 회수 예고(2분) 때 메시지를 바로 큐에 돌려놓기(숨김 시간 0) | 다른 작업자가 처음부터 다시 계산(계산 손해는 있지만 실패 없음) → 작업자도 스팟 가능(온디맨드 대비 약 1/3 비용). 300초를 끊김 없이 보장하려면 작업자만 온디맨드 NodePool |
| 4 | KEDA SQS 기준 "큐 메시지 수 ÷ 작업자당 1", 최소 0 | 큐가 비면 작업자 0개, Karpenter가 노드 정리. 첫 작업은 노드·파드가 뜨는 1~2분 늦게 시작(비동기라 허용) |
| 5 | 접수할 때 큐 길이로 예상 대기 시간 계산 | 화면에 "약 N분 뒤 시작" 안내, 예상 대기가 너무 길면(예: 30분) **접수 때 즉시 거절**, 큐 길이 상한으로 비용 폭주 방지 |
| 6 | (선택) 바로 계산 자리가 없을 때 503 대신 "작업으로 접수할까요?" | 거절 대신 조금 늦은 결과. 화면 작업 필요 |
| 7 | 없어지는 것 | 메모리 대기열(`pool.rs`), "멈춘 작업" 규칙(`stale.rs`), 종료 때 대기 작업 취소(lab-Q17) |

| 값 | 지금(10-13장) | SQS + 분리 후 |
|---|---|---|
| `api.timeoutSec` | 35 | 약 45 |
| API 파드 | 동기 3 + 비동기 1, 550Mi, CPU 700m | 동기 3, 약 350Mi |
| 작업자 | API 파드 안 | 별도 Deployment, 동시 1, 약 256Mi, 0개까지 |
| 확장 기준 | KEDA 파드당 동시 계산 1 | API: 동시 바로 계산 / 작업자: 큐 메시지 수 |
| 노드 | 한 종류 | API 스팟, 작업자 스팟(예고 때 돌려놓기) 또는 온디맨드 |

## 5. CI/CD
```
프런트 변경 → GitHub Actions(OIDC) → npm build(lab 설정) → S3 업로드 (index.html no-cache)   ← 2단계에서 추가
백엔드 변경 → GitHub Actions(OIDC) → cargo test → docker build(arm64) → ECR push(태그=SHA)
                                   → 매니페스트 이미지 태그 커밋 → ArgoCD가 끌어와 반영
인프라 변경 → 사람이 멱등 스크립트 실행(처음엔 수동, lab-Q05)
```
- 워크플로는 `.github/workflows/` 바로 아래에만 둘 수 있어(하위 폴더 불가) 서비스는 파일 이름 앞부분으로 나눈다(`.github/workflows/README.md`).
- 이미지 워크플로: `.github/workflows/app-bird-3-image.yml`. **기본 자동**(사용자 2026-12-03): 파드용 코드가 따로 있으므로(lab-D014) 코드가 바뀌면 이미지도 만든다. 끄기는 저장소 변수 `LAB_IMAGE_AUTO=false`, 수동 실행은 언제나 가능, CI 역할 시크릿이 없으면 건너뜀(`infra/runbook.md` 0-3장). 상용 `backend/`가 바뀌어도 `pod/`가 그 라이브러리를 쓰므로 빌드한다(실행 1회 약 10~15분, GitHub Actions 사용 시간). 자동이면 `main`에서 앱 코드(백엔드·설정)나 `services/app-bird-3/build/image/`가 바뀔 때, 수동이면 실행할 때 arm64 이미지를 x86 실행기에서 교차 컴파일해 ECR에 push한다. 태그는 커밋 7자리, 이미 있으면 건너뛴다(태그 변경 불가). 역할 `app-bird-3-ci`는 ECR push만 할 수 있다(`infra/runbook.md` 0-3장). **빌드 캐시**(lab-Q13): Dockerfile을 plan → deps → build 단계로 나눠 의존 크레이트 층을 따로 두고(cargo-chef와 같은 방식), BuildKit 캐시를 `actions/cache`(키 = `Cargo.lock`·`Cargo.toml`·toolchain·Dockerfile 해시)에 저장한다. 의존성이 같으면 deps 층을 캐시에서 쓰고 우리 크레이트만 빌드한다. 로컬 측정(x86, 교차 컴파일 없음): deps 158초, 앱 26초. 첫 CI 실행은 캐시 없이 약 6분.
- **배포 태그 커밋**(lab-D016 방식 A, 2026-12-04): 이미지 워크플로의 `deploy-tag` 작업이 이미지 준비 뒤 `services/app-bird-3/cluster/apps/<앱>/base/kustomization.yaml`의 `newTag`를 커밋 7자리로 바꿔 **main에 직접 커밋**한다(`set-tag.py`: 같은 태그면 그대로, 이미 더 새 커밋 태그면 그대로, push가 겹치면 최대 4번 다시 시도). 레지스트리 주소(계정 ID)는 Git에 없고 ArgoCD Application·`tmp-apply.sh`가 넣는다. GITHUB_TOKEN으로 push해 다른 워크플로를 다시 부르지 않는다. main 보호 규칙(lab-Q11)을 켜면 이 작업을 예외로 둬야 한다.
- **매니페스트 검사**(lab ④ 방식 B, lab-D018, 2026-12-04): `.github/workflows/app-bird-3-manifests.yml`. 배포와 따로 돌고 아무것도 배포하지 않는다(클러스터·AWS 접속 없음, 비용 0). 작업 브랜치(`claude/**`) push에서만 `cluster/`·lab 설정이 바뀔 때 돈다(main은 같은 커밋이 올라가므로 다시 돌리지 않음, main을 직접 고쳤으면 수동 실행). 검사: `make-settings.sh --check`(파드 설정 최신·lab 테이블), `kubectl kustomize` 묶기, `cluster/tools/ci/check-manifests.py`(형식·네임스페이스·이미지 태그·ConfigMap 참조·ingress/argocd 파일·Application 경로). 작업 브랜치에서 초록불일 때만 main 병합을 제안한다. main 병합을 강제로 막지는 않는다. CI 태그 커밋(GITHUB_TOKEN)은 이 검사를 부르지 않는다. 끄기: 저장소 변수 `LAB_MANIFESTS_AUTO=false`, 수동 실행은 언제나 가능.
- CI는 클러스터에 접속하지 않는다(GitOps pull). 클러스터가 꺼져 있어도 CI는 돌고, 다음 생성 때 ArgoCD가 최신 상태를 적용한다.
- 상용 app-bird-2 CI는 그대로 둔다. lab 빌드 연결 방식은 lab-Q02.

## 6. 관측
| 층 | 보이는 것 | 수단 |
|---|---|---|
| CloudFront | 전체 트래픽(캐시 적중, 화면 요청 포함) | CloudWatch(us-east-1), 표준 로그(S3) |
| ALB | 백엔드까지 온 `/api` | CloudWatch(서울), 액세스 로그(S3) |
| 파드 | 앱 내부 처리 | Prometheus, Loki(저장소 S3) |
**층별 도달 범위와 정상 기준(2026-12-06 대화)** — 층마다 요청이 오는 곳이 다르고, 그 요청을 유일하게 보는 곳도 다르다.
| 층 | 도달하는 요청 | 그 층만 보는 것 | 정상 범주 | 이상 신호 |
|---|---|---|---|---|
| CloudFront | 사용자의 모든 요청 | `/api`가 아닌 경로(화면, S3로 감) | 화면 캐시 적중 높음, 화면 404 약간(엉뚱한 주소·봇) | 5xx 증가, 요청 급증, 캐시 적중률 급락 |
| ALB | CloudFront가 넘긴 `/api` + 직접 두드리는 요청 | 규칙에 안 맞는 요청(비밀 헤더 없음·다른 host → ALB 기본 404), 파드에 못 닿은 실패(502/503/504) | 거의 다 파드로 전달, 직접 접속 404 약간 | ELB 5xx(노드 장애 때 2분 50초 끊김이 여기 남음), 정상 대상 0, 직접 접속 404 급증(우회 시도) |
| 파드(Prometheus) | ALB를 통과한 요청만(`/api/없는경로`도 여기 옴 → 앱 404) | 앱 내부 처리(상태 코드·응답 시간·자원) | 200 위주, 앱 404 약간 | 앱 5xx, 응답 시간 증가, CPU·메모리 포화, 재시작 |
- 위 층은 아래 층 요청도 다 센다. 위 층 수 − 아래 층 수 = 중간에서 끝난 요청. 그래서 대시보드는 세 층을 위→아래로 나란히 둔다.
- 같은 404라도 뜻이 다르다(CloudFront: 화면 주소 실수 / ALB: 우회 접속 차단 / 앱: 없는 API).
- 파드 층을 Prometheus로 보려면 앱이 요청 지표를 내야 한다(lab-Q01·Q24). ALB IP 방식이라 중간 프록시가 없고, node-exporter·cAdvisor는 바이트 수만 본다.
- CloudWatch 지표는 개수만 준다(어떤 경로였는지 X). 경로는 액세스 로그(S3) + Athena.
- 캐시에서 끝난 요청과 화면 요청은 ALB·파드에 오지 않는다. 그래서 Grafana에 CloudWatch 데이터 소스를 붙여 세 층을 한 화면에서 본다.
- 요청 추적: CloudFront가 원본에 보내는 `X-Amz-Cf-Id`를 앱 로그에 남긴다.
- 로그는 S3에 쌓고 Athena로 조회한다. RDS·DynamoDB에 로그를 쌓지 않는다(lab-D007).
- 비용: CloudFront 추가 지표는 배포당 월 약 $0.6, 실시간 로그는 쓰지 않는다.

**7단계 구성 방향(사용자 2026-12-06 대화, 확정은 7단계에서)**
| 종류 | 도구 | 저장 | 클러스터를 끄면 |
|---|---|---|---|
| 메트릭 | Prometheus(kube-prometheus-stack: operator·node-exporter·kube-state-metrics, Alertmanager 끔) | 노드 디스크(emptyDir, 2일·4GB) → 나중에 Thanos로 S3 | 사라짐(켜 있는 동안만 본다). 길게 남기려면 나중에 S3(Thanos·Mimir) 또는 관리형 Prometheus로 보내기 |
| 로그 | Alloy(노드마다, 파일로 읽음) + alloy-events(이벤트, 1개) → Loki(SingleBinary 1개) | S3(7일, 수명 주기 14일) | 남음 |
| 트레이스 | (나중) 앱 OpenTelemetry → Tempo | S3 | 남음. 앱 코드 작업이라 앱 지표(lab-Q24)와 같이 |
| 화면 | Grafana(+ CloudWatch 데이터 소스) | 대시보드는 저장소 파일 | 다시 켜도 같음 |
**진행(사용자 2026-12-06)** — 메트릭 S3 보관 방법을 비교(차트를 받아 확인)하고 **4번 안(단계적)부터** 하기로 함.
| 안 | 내용 | 판단 |
|---|---|---|
| Alloy + Mimir | mimir-distributed 6.2.3(Mimir 3.2.7)은 단일 모드가 없고 부품 10가지 이상 + Kafka → 관리 노드(4GB)에 너무 무거움 | 제외(단일 파드 직접 매니페스트는 공식 밖) |
| Prometheus + Thanos | sidecar가 2시간 블록을 S3에 올림, 옛 데이터는 Thanos store·query. kube-prometheus-stack이 sidecar 지원 | **메트릭 S3 보관은 이 안으로 나중에** |
| 관리형 Prometheus(AMP) | 샘플 수 요금 → 기본 지표를 다 모으면 클러스터 비용과 비슷하거나 더 | 제외 |
| **단계적(채택)** | ① 지금: kube-prometheus-stack(Prometheus emptyDir 2일·4GB, Grafana, 알림 끔) ② 다음: Alloy → Loki(SingleBinary) → S3 ③ 나중: Thanos로 메트릭 S3 | 화면을 가장 빨리 봄 |
- ①은 `cluster/platform/kube-prometheus-stack/`(차트 94.5.0). PVC(EBS)를 쓰지 않는 이유: 관리 노드가 스팟 1대라 다른 가용 영역에 다시 뜨면 EBS를 못 붙여 Pending, 끌 때 남는 볼륨 비용, 어차피 끄면 지움. 노드가 바뀌면 그때까지 메트릭은 잃는다.
- Grafana 관리자 비밀번호: Secret `monitoring/grafana-admin`을 `install.sh`가 없을 때만 무작위로 만든다(깃·SSM에 값 없음, ArgoCD 초기 비밀번호와 같은 성격). 차트가 만들게 두면 ArgoCD가 그릴 때마다 새 값 → 파드 계속 재시작.

**② 로그: Alloy → Loki → S3 (사용자 2026-12-08 확정, 코드 준비·AWS 반영 전)**
| 결정 | 값 | 이유 |
|---|---|---|
| 보관 | Loki 7일(compactor 삭제), S3 수명 주기 14일(안전장치) | 실습 로그는 짧게, 비용·삭제 누락 대비 |
| 범위 | 모든 네임스페이스 + 쿠버네티스 이벤트(재시작·Pending·스케줄 실패) | 로그가 적어 거르는 이득보다 빠뜨리는 손해가 큼 |
| 관리 노드 | t4g.medium(4GB) 그대로 먼저, 부족하면 키움 | 아래 "메모리 계산" |
| Loki 형태 | SingleBinary 1개, 스키마 v13(TSDB), WAL 노드 디스크(hostPath, 처음 emptyDir → 아래 유실 대비 ②로 바꿈) | 차트 기본의 memcached 캐시(GB 단위 요청)·gateway·canary·여러 부품은 끔. **S3에 자주 올림**: `chunk_idle_period` 5m, `max_chunk_age` 20m(기본은 1~2시간 모음), `ingester.wal.flush_on_shutdown` true(정상 종료 때 S3에 올리고 끝냄, 유예 60초. Loki 3.x는 wal 아래 — 처음에 ingester 바로 아래 둬서 설정 해석 실패, 2026-12-08 첫 시험에서 발견). Loki는 1개 유지(사용자 2026-12-08): 관리 노드가 1대라 2개를 둬도 노드가 사라지면 함께 죽음. 관리 노드 2대(다른 가용 영역)가 되면 2개 검토(열린 결말) |
| Alloy 형태 | **노드마다 DaemonSet**(자기 노드 `/var/log/pods` 파일 읽기) + **alloy-events Deployment 1개**(이벤트) | 사용자 2026-12-08. 처음 안(관리 노드 1개가 API로 모든 파드 읽기)보다 API 서버 부담 없음, 짧게 산 파드 로그도 덜 놓침, 노드가 늘어도 그대로. 대가: 노드마다 메모리 약 64Mi(+리로더 약 50Mi). 이벤트는 한 곳에서만 모아야 중복이 없어 따로 1개 |
| 라벨 | namespace, pod, container, app, node(+ 이벤트 job) | 라벨이 많으면 Loki가 느려짐. `request_id`는 본문 검색 |
| 저장 권한 | S3 `app-bird-3-loki-…`(base, Retain, 공개 차단·암호화·HTTPS 강제), 역할 `app-bird-3-loki`(base, 이 버킷만), Pod Identity `monitoring/loki`(cluster) | 키 없음. 노드 → S3는 게이트웨이 엔드포인트(전송비 없음) |
| 비용 | S3 저장·요청 월 몇십 원 수준 | 로그 양 적음 |

유실 대비(사용자 2026-12-08). 장치: ① Loki `flush_on_shutdown`(종료 유예 60초) ② Loki WAL을 노드 디스크 `/var/lib/loki`(hostPath, initContainer가 10001로 chown) ③ Alloy 읽은 위치를 노드 디스크 `/var/lib/alloy` ④ Alloy 재시도 약 20분 ⑤ `max_chunk_age` 20m ⑥ **aws-node-termination-handler**(IMDS): 스팟 2분 예고에도 drain.
- 바로잡음: EKS 관리형 노드 그룹은 **재조정 권고**에만 "새 노드 먼저 → drain"을 하고, **2분 중단 예고만 오면 drain하지 않는다**(노드가 사라진 뒤 자동 확장 그룹이 새로 띄움, 3~5분). 그래서 ⑥을 더함.
| 상황 | 예상된 교체(정상 종료) | 예상치 못한 교체 |
|---|---|---|
| 앱 파드 | 거의 0 | 거의 0(로그는 노드 파일) |
| Alloy | 0, 중복 없음(③) | 0, 마지막 몇 초 중복 가능 |
| alloy-events | 거의 0(이벤트는 API에 약 1시간 남음, 다시 읽음) | 같음, 일부 중복 가능 |
| Loki | 거의 0(①) | 컨테이너 재시작·파드 재생성 모두 거의 0(②, 같은 노드로 돌아옴) |
| 앱 노드 | 거의 0(재조정 권고 또는 ⑥ drain) | 몇 초~몇십 초(그 노드의 못 보낸 파일) |
| 관리 노드 | 거의 0(재조정 권고 또는 ⑥ drain → ①). 멈춘 3~5분은 ④로 기다림 | **최대 20분치**(⑤): 예고 없는 장애만 남음(드묾) |
| 클러스터 끄기 | **12-09 확인: 약 10분 유실**(스택이 Loki 권한을 노드그룹보다 먼저 지움, 실험 13). 대책: `down.sh` logs 단계(권한 있을 때 Loki 정상 종료) + 노드그룹이 Pod Identity에 DependsOn. **대책 뒤 재확인 필요** | — |

예고 없는 노드 소실(사용자 2026-12-08 논의). 종료 절차 없이 노드가 사라지는 경우만 "최대 20분치" 유실이 남는다(실험 11의 `terminate-instances`는 OS 종료 절차를 거쳐 유실 0).
| 원인 | 누구 몫 | 대비 |
|---|---|---|
| AWS 호스트·AZ 장애, 전원 | AWS | 막을 수 없음 → 견디기: 8단계에서 관리 노드 2대(다른 AZ) + Loki 2개, 앱 노드 2대 이상(다른 AZ) |
| 커널 패닉 | 우리 | 최신 AL2023 AMI 사용, 특권 파드 최소(NTH hostNetwork, Alloy) |
| 노드 전체 메모리 고갈 | 우리 | 파드별 메모리 limit(완료), kube-reserved·축출 기준(EKS AMI 기본값) |
| 노드 이상 감지·자동 복구 | 우리 | **없음**: 관리형 노드 그룹은 EC2 상태 검사 실패 때만 교체 → lab-Q42 |
결론: 우리 쪽 대비를 잘하면 남는 하드웨어 장애는 AWS 장애이고, 그건 이중화로 견딘다.
시험 아이디어(미정, lab-Q42): 관리 노드를 커널 강제 크래시로 종료 절차 없이 죽여 실제 유실량 측정.
`kubectl debug node/<관리 노드> -it --image=busybox:1.36 --profile=sysadmin -- chroot /host sh -c 'echo c > /proc/sysrq-trigger'`

메모리 계산(관리 노드, 설정 기준): 기존 예약 약 950Mi(Prometheus 400, Grafana 128, LB Controller 128, CoreDNS 70, 나머지) + Loki 256Mi + Alloy 64Mi + alloy-events 48Mi(+리로더 각 약 50Mi) ≈ 1.4GiB. 앱 노드에도 Alloy 약 114Mi(앱 파드 2개 1.1GiB와 함께 들어감) / 쓸 수 있는 약 3.3GiB. 단 **ArgoCD는 예약 0인데 실제 500~900Mi 추정** → 실제 사용 2~2.7GiB까지 가능. 켤 때 `kubectl top`으로 재고, 2GiB를 넘으면 `m7g.large`. ArgoCD에도 예약값을 넣는 것을 검토(열린 결말).

적용 순서(AWS 반영은 사용자 허락 후): ① `lab-base` 스택 업데이트(버킷·역할 추가) ② 클러스터 켤 때 `lab-cluster`가 Pod Identity 연결 ③ 메인 병합 → ArgoCD가 `platform-loki`·`platform-alloy` 생성, Grafana에 Loki 데이터 소스. 확인: Grafana Explore `{namespace="app-bird-3"}`(앱 노드 Alloy), `{namespace="argocd"}`(관리 노드 Alloy), `{job="kubernetes-events"}`, S3에 조각 파일, **껐다 켠 뒤에도 이전 로그 조회**.

첫 적용 결과(2026-12-08):
| 확인 | 결과 |
|---|---|
| 배포 | base(버킷·역할)·cluster(Pod Identity) 정상. `platform-alloy`·`alloy-events`·`aws-node-termination-handler` 바로 Healthy |
| Loki 첫 실패 | `field flush_on_shutdown not found in type ingester.Config` → CrashLoopBackOff. Loki 3.x는 `ingester.wal.flush_on_shutdown`. 고친 뒤에도 StatefulSet은 한 번도 Ready가 안 된 파드를 자동 교체하지 않아 `kubectl delete pod loki-0`으로 다시 띄움 → Healthy. 나머지 설정 키는 Loki 3.6.11 소스와 대조해 확인 |
| 수집 | Loki 라벨 `namespace`: app-bird-3·argocd·external-dns·kube-system·monitoring(앱·관리 노드 Alloy 모두), `job`: kubernetes-events. Alloy 오류 없음(설정 문법 실행 검증을 대신함) |
| S3 | 켠 뒤 약 10분에 객체 44개·약 280KB(조각 + TSDB 색인) |
| 메모리(Prometheus `container_memory_working_set_bytes`) | 관리 노드 **1,525MiB**(약 3.3GiB 중 46%) → 4GB 유지. Grafana 470(본체+보조 2), Prometheus 363, ArgoCD 합 약 300, Loki 51, Alloy 노드마다 51~66, alloy-events 46. 앱 노드 166(계산 없을 때) |
| 참고 | metrics-server가 없어 `kubectl top` 안 됨 → Prometheus로 잰다. Loki 이미지에 `wget` 없음 → port-forward로 API 조회 |
| 남은 확인 | 껐다 켠 뒤 이전 로그 조회(끄기 직전 로그 포함) |
- Alloy는 메트릭·로그·트레이스를 모두 모을 수 있다(트레이스는 앱이 OTLP로 보내야 함, Beyla(eBPF)는 앱 수정 없이 HTTP 지표 — lab-Q24 후보). 노드마다 둘 때 클러스터에 하나뿐인 대상은 클러스터링으로 나눠 긁는다.
- 직접 운영(관리형 Grafana는 사용자당 월 9달러라 제외). 알림(Alertmanager)은 처음엔 끄고 화면부터.
- 자리: 관리 노드(`pool=platform`)에 올린다(10-11장). 메모리 약 1.1~1.5GB 추가.
- 순서: ① 노드 자리(완료: 관리 노드) ② Prometheus·Grafana(port-forward로 보기) ③ Loki·Alloy(S3) ④ CloudWatch 연결 ⑤ 관리 화면 주소(lab-Q28) ⑥ 앱 지표(lab-Q24)·알림·트레이스.

## 7. 비용
**켜져 있을 때 (시간당)**
| 항목 | 금액 |
|---|---|
| EKS 컨트롤 플레인 | $0.10 |
| 앱 노드 c7g.large 스팟 1대 | 약 $0.03 |
| 관리 노드 t4g.medium 스팟 1대 | 약 $0.01 |
| ALB | 약 $0.0225 + LCU(lab은 거의 0) |
| 공인 IPv4(개당 $0.005, 노드 2 + ALB 2) | 약 $0.02 |
| **합계** | **약 $0.19** (2026-12-06 노드 분리 구조, 추정. 이전 온디맨드 2대 안은 약 $0.31~0.33) |

**요청·응답에 비례하는 비용(2026-12-06 대화)**: CloudFront 요청(1만 건 약 $0.01)·밖으로 나가는 전송(1GB 약 $0.12) — 매달 무료 1천만 건·1TB(캐시 적중이든 원본까지 갔든 404든 CloudFront가 받은 요청은 모두 셈). CloudFront→ALB·S3 전송, ALB→파드 전송은 무료. 캐시는 CloudFront 요금은 못 줄이고 뒤쪽(S3 요청·ALB·파드)을 줄인다(엣지마다 첫 요청·TTL 만료·무효화 때는 원본까지 감). → lab 비용은 요청이 아니라 **켜 둔 시간**이 좌우한다.

**이미 줄여 둔 것**: NAT 없음(공인 서브넷 + VPC 엔드포인트, NAT면 시간당 +$0.045·처리 요금), 스팟·Graviton, DynamoDB 요청당 요금, ALB 1개 공유, 명령 한 줄 켜기·끄기. **남은 것**: 자동 끄기(lab-Q34)가 가장 효과 큼.
**함정(추가)**: EKS 버전이 표준 지원을 벗어나면 연장 지원으로 **시간당 $0.60**(6배). `cluster.kubernetesVersion`은 null(기본 버전) 유지, 오래된 버전 고정 금지.

**꺼져 있을 때 (월)**: ECR 저장 약 $0.1, S3·CloudFront $0~0.5, DynamoDB 온디맨드 약 $0, VPC(NAT 없음) $0, Route 53 레코드 약 $0 → **약 $0.1~0.6**.

**함정**: 지우고 나서 남는 ALB, Karpenter EC2, EIP. 삭제 순서(`infra/runbook.md` 2장)를 지킨다.

## 8. 계정과 권한
- 관리 계정(app-bird-2와 같음). `stock`(Lightsail)과 그 레코드는 건드리지 않는다.
- **사람**: IAM 사용자 `lab`, 그룹 `lab-operators`, 정책 `lab-operators-policy`(`services/app-bird-3/manual/iam/lab-operators-policy.json`). 루트가 한 번 만든다(`infra/runbook.md` 0-1장). app-bird-2의 `calc`와 같은 방식이고, 사용자를 나눠 상용 calc 자원을 실수로 바꾸는 일을 줄인다.
- **CI**: OIDC 역할 `app-bird-3-ci`(ECR push, S3 업로드만). 기존 GitHub OIDC 공급자를 쓰고, 없으면 루트가 만든다.
- **파드**: Pod Identity로 파드별 역할(앱, LB Controller, external-dns, Loki, Grafana, Karpenter). `lab-cluster` 스택이 만든다.
- **kubectl 접속**: EKS 접근 항목(access entry)으로 사용자 `lab`에 클러스터 관리자를 준다. 템플릿에 적어 재생성 때도 같게 한다.

### 8-1. `lab-operators-policy` 요지
| 구분 | 내용 |
|---|---|
| 허용 | CloudFormation, EKS, EC2(VPC·노드), ELB, Auto Scaling, CloudFront, ACM, CloudWatch·Logs, SQS·EventBridge(Karpenter), Athena·Glue(로그 조회), CloudShell, 가격·할당량 조회와 증설 요청 |
| 허용(이름으로 좁힘) | S3 버킷·DynamoDB 테이블 `app-bird-3-*`, ECR 저장소 `app-bird-3/*`, IAM 역할·정책·인스턴스 프로파일 `app-bird-3-*`(만들기·PassRole) |
| 허용(조건) | 서비스 연결 역할은 EKS·노드그룹·ELB·Auto Scaling·Spot만. Route 53 레코드는 `lab`, `origin-lab`과 그 인증서 검증 레코드만, 종류는 A·AAAA·CNAME·TXT |
| 읽기만 | IAM, Route 53, Budgets, 비용 탐색기 |
| 거부 | 서울·us-east-1 밖 리전, Lightsail(`stock` 보호), 조직·계정, 도메인 등록, 호스팅 영역 생성·삭제, IAM 사용자·접근 키·그룹 정책, OIDC 공급자 변경, `AdministratorAccess`·`IAMFullAccess`·`PowerUserAccess` 붙이기, 이름이 `lab-`가 아닌 CloudFormation 스택 변경·삭제 |

### 8-2. 한계 (알고 쓰기)
- EC2, ELB, CloudFront는 이름으로 좁히지 않았다. 계정의 다른 자원(상용 calc의 CloudFront 포함)도 바꿀 수 있다.
- `app-bird-3-*` 역할에 넓은 인라인 권한을 넣는 것은 막지 못한다. 막으려면 권한 경계(permissions boundary)가 필요하다(lab-Q08).
- 정책 문법은 로컬에서만 확인했다. 실제 적용 후 IAM Access Analyzer의 정책 검사와 각 단계 실행으로 부족한 권한을 보완한다.

## 9. 확장 자리 (lab-D012)
| 스택 | 붙는 방식 | AWS 쪽 | 클러스터 쪽 | 주의 |
|---|---|---|---|---|
| Karpenter | 앱 노드를 필요할 때 생성(Spot) | 컨트롤러 역할, 서브넷 태그(1차는 SQS·EventBridge 안 씀, 노드 역할은 관리형과 같음, lab-D033) | Helm, NodePool, EC2NodeClass | 관리형 노드그룹은 시스템용으로 작게 유지. 삭제 순서 |
| GPU | Karpenter GPU NodePool, 쓸 때만 | – | NVIDIA device plugin, taint | 시간당 약 $1 이상, GPU 할당량 증설 요청 |
| STT·TTS 관리형 | Transcribe·Polly 호출 | 파드 IAM | – | 사용량 과금 |
| STT·TTS 직접 | 모델 서버를 GPU 파드로 | 모델 파일 S3(`lab-base`) | Deployment | 큰 이미지 |
| Redis 캐시 | 클러스터 안 파드 | – | Helm | 지워져도 됨 |
| Redis 보존 | ElastiCache Serverless | `lab-base`(VPC 안) | 접속 정보 | 최소 과금 |
| RDS | Aurora Serverless v2(0으로 일시 정지) | `lab-base`(VPC 안) | Secret | 앱에 Postgres 저장소 구현 필요 |

## 10. 다중 앱 설계 (lab-D021~D025, 2026-12-04)
여러 도메인·여러 서비스가 늘고 줄어도, 클러스터·ALB를 공유해 비용을 낮추고, 앱 하나를 IaC로 따로 넣고 뺄 수 있게 한다. 파일 작업은 클러스터 전에 한다(아직 미반영).

### 10-1. 구조 (lab-D021)
```
도메인 ─1:1─ 앱(폴더 = 네임스페이스) ─1:N─ 서비스(Deployment) ─ 노드는 모든 앱이 공유
```
| 항목 | 앱마다 | 공유 |
|---|---|---|
| 폴더 | `cluster/apps/<앱>/`(서비스가 여럿이면 하위 폴더) | `cluster/argocd/`, `cluster/platform/`(LB Controller·external-dns·관측·Karpenter) |
| ArgoCD | ApplicationSet이 폴더마다 Application 자동 생성 | ApplicationSet `apps`·`platform`, AppProject 2개(`apps`는 `lab-*` 네임스페이스만) |
| 네임스페이스 | `lab-<앱>` | |
| 이미지 | ECR `app-bird-3/<앱>` | 이미지 CI는 두 번째 앱이 생길 때 공용화(바뀐 앱만 빌드, `set-tag.py <앱> <태그>`) |
| 파드 권한 | IAM `app-bird-3-<앱>` | |
| 입구 | Ingress(자기 호스트) | **ALB 1개**(Ingress 그룹) |
| 노드 | | 공유. 늘릴 땐 크기보다 개수(Karpenter). VPC CNI **프리픽스 위임**(노드당 파드 29 → 110) |
- 첫 앱 이름은 **`lab`**(사용자 2026-12-04, lab-D026): 폴더 `cluster/apps/lab/`, 네임스페이스 **`app-bird-3`**(규칙 `lab-<앱>`의 예외), ECR `app-bird-3/lab`(새 저장소, 사용자가 만듦), 파드 역할 `app-bird-3-lab`, 태그 `App=lab`. 네임스페이스는 앱마다 정할 수 있고, AppProject `apps`의 허용 목록에 넣는다.

- **관측 도구 위치**(7단계, 사용자 2026-12-04): 클러스터 안 도구(Prometheus, Loki, Alloy, Grafana와 대시보드)는 `cluster/platform/<부품>/`. 앱별 수집 설정(ServiceMonitor, 앱 대시보드)은 `cluster/apps/<앱>/`(앱과 같이 넣고 뺌). 로그 버킷은 base 스택(보존), Loki·Grafana 파드 역할은 cluster 스택. 그때 AppProject `platform`에 네임스페이스 `monitoring`과 차트 저장소(prometheus-community, grafana)를 연다. 메모리 약 1~2GB라 노드 2개나 Karpenter가 필요할 수 있다.

### 10-2. IaC 스택 (lab-D022)
| 스택 | 리전 | 내용 | 수명 | 개수 |
|---|---|---|---|---|
| `app-bird-3-base` | 서울 | VPC·서브넷·엔드포인트, 클러스터·노드 역할, 플랫폼 파드 역할(LBC·external-dns·Loki·Karpenter), Loki 로그 버킷, 노드 실행 템플릿 | 유지 | 1 |
| `app-bird-3-cluster` | 서울 | EKS, 노드그룹 2개(앱·관리), 애드온(프리픽스 위임), **Pod Identity 연결**(플랫폼 4개 + 앱 목록 `Fn::ForEach`), 접근 항목 | **켰다 껐다** | 1 |
| `app-bird-3-app-<앱>` | 서울 | 파드 역할, 원본 인증서(앱 도메인), (화면 있으면) S3·CloudFront·DNS | 쉽게 지움 | 앱마다 |
| `app-bird-3-app-<앱>-data` | 서울 | 테이블, ECR(`DeletionPolicy: Retain`) | 보존 | 앱마다 |
| `app-bird-3-app-<앱>-edge` | us-east-1 | CloudFront 인증서(화면 있는 앱만) | 쉽게 지움 | 앱마다 |

규칙
1. 이름은 앱 이름 하나로 정해진다(`lab-<앱>`, `app-bird-3/<앱>`, `app-bird-3-<앱>`). **도메인은 예외: 앱별 매개변수**(lab-D025).
2. 오래 남길 것(데이터·이미지)과 지울 것(클러스터·앱 런타임)을 다른 스택에 둔다.
3. Git에 AWS 고유값(ARN·계정 ID)을 적지 않는다. 인증서는 ALB Controller가 호스트로 찾고, 레지스트리는 설치 때 계산한다.
4. Pod Identity 연결은 클러스터 스택에 둔다. 앱 목록의 기준은 **Git `cluster/apps/*` 폴더**(스크립트가 읽어 매개변수로 넘김).
5. 컨트롤러가 만든 자원(ALB·DNS 레코드)은 클러스터를 지우기 전에 Ingress부터 지워 정리하고, ALB 0개를 확인한다.
- 손으로 만드는 것: CI 역할 `app-bird-3-ci`(runbook 0-3), 사람 권한(lab-D013).
- 도구는 CloudFormation 유지(lab-D006). 앱이 수십 개로 늘면 Terraform/CDK를 다시 검토.

### 10-3. 비용 (lab-D023)
| 설계 | 효과(추정, 서울) |
|---|---|
| 클러스터 1개·ALB 1개 공유 | 앱마다 제어부 월 $73·ALB 월 약 $20을 아낌. 앱이 늘수록 앱당 비용 감소(앱 1개 시간당 약 $0.22~0.32 → 20개면 앱당 약 $0.02) |
| 쓸 때만 켬(클러스터 스택만 지움) | 상시 월 약 $230 → 예: 주 2일×6시간 월 약 $15. 꺼져 있을 때 월 $1~2 |
| 도메인별 CloudFront·앱별 인증서 | 고정비 없음 |
| arm64, NAT 없음, 프리픽스 위임 | 노드·네트워크 비용 절감 |

규칙
6. 모든 자원에 태그 `Service=app-bird-3`, `App=<앱>`(공유 노드는 EKS 비용 분할 데이터로 앱별 확인).
7. 파드 requests는 실제 사용량에 맞춘다: **calc CPU requests 1500m → 500m**(limits 2 유지). 2026-12-06 **700m**로 바뀜(노드당 2개, 10-12장·lab-Q37).
8. lab 노드는 **최소 1개**로 시작(필요하면 2).
9. 지운 뒤 확인: ALB 0, 연결 안 된 EIP 0, EC2 0.
10. Spot은 Karpenter 단계에서 앱 노드에만, 시스템 노드는 온디맨드.

### 10-4. 앱 추가·삭제 (lab-D024)
**추가**: ① `app-<앱>-data`·`app-<앱>`(·`-edge`) 스택 → ② 이미지 CI → ③ Git `cluster/apps/<앱>/` 추가 → ④ 클러스터 스택 앱 목록 갱신(Pod Identity 연결). 다른 앱·클러스터는 그대로.
**삭제**: ① Git 폴더 삭제(ArgoCD가 파드·Ingress 삭제 → ALB 규칙·DNS 정리) → ② 정리 확인 → ③ 클러스터 스택 앱 목록에서 제거 → ④ `app-<앱>` 스택 삭제(서비스만 내림) → ⑤ 완전 삭제면 `-data`도 삭제(ECR 이미지 비우고).
- 순서를 `cluster/tools/add-app.sh`·`remove-app.sh`로 묶었다(2026-12-04): add는 Git 뼈대(app.yaml, base, 선택 ingress)를 만들고 예외 네임스페이스를 AppProject에 넣고 검사한 뒤 AWS 할 일을 보여 준다. remove는 `plan → git → (커밋·병합) → verify` 단계로 진행하고 AWS 정리 목록을 보여 준다. AWS는 직접 바꾸지 않는다(IaC 뒤 스택 생성·삭제로 바꿈).
- ApplicationSet 템플릿에 리소스 정리 finalizer를 넣는다(폴더를 지우면 클러스터 자원도 삭제).
- external-dns는 `policy: sync` + TXT 소유 표시(자기가 만든 레코드만 지움, 상용 레코드 보호).

### 10-5. 도메인 (lab-D025)
- 도메인은 **앱별 매개변수**로 받는다(이름 규칙에서 만들지 않음). 규칙은 아직 정하지 않았다(lab-Q31).
- 원본 인증서는 앱 스택이 그 도메인으로 만든다(Route 53 DNS 검증 자동, 무료). ALB 하나에 인증서 25개까지라 앱 25개까지는 앱별 인증서, 넘으면 와일드카드로 묶는다.
- CloudFront 인증서는 us-east-1에만 만들 수 있어 화면 있는 앱은 `-edge` 스택을 둔다.


### 10-6. 손으로 만든 것 → 자동화 범위 (2026-12-04, 사용자 확인)
스택 배치는 10-2(lab-D022)를 따른다.

**자동화(CloudFormation)로 옮김**
| 손으로 만든 것 | 스택 |
|---|---|
| VPC, 서브넷 2개, S3·DynamoDB 엔드포인트, 태그 예산 | `base` |
| EKS 클러스터·노드 역할, 실행 템플릿 `app-bird-3-node`, LBC·external-dns 역할 | `base`(2026-12-04 템플릿 작성 때 변경: 무료·유지 자원이라 켜고 끌 때 다시 만들지 않음) |
| Pod Identity 연결, 접근 항목 | `cluster` |
| 역할 `app-bird-3-lab`, 원본 인증서 `origin-lab`, S3 프런트 버킷, CloudFront `app-bird-3-lab` | `app-lab` |
| DynamoDB `app-bird-3-data`, ECR `app-bird-3/lab` | `app-lab-data`(Retain. 이미 있는 자원은 가져오기, lab-Q07) |
| us-east-1 인증서 `lab.nc2030.com` | `app-lab-edge` |

**손으로 남김**
| 항목 | 이유 |
|---|---|
| 사람용 IAM(사용자 `lab`, 그룹·정책, `SignInLocalDevelopmentAccess`) | 자동화를 돌리는 사람 권한. 루트가 한 번 |
| CI 역할 `app-bird-3-ci`, 배포 역할(lab-D029) | 자동화의 열쇠. 템플릿은 두되 한 번만 배포(`base`에서 분리 검토) |
| SSM SecureString(`/app-bird-3/origin-verify`, `/app-bird-3/argocd/deploy-key`) | CloudFormation은 SecureString을 만들 수 없고, 비밀을 템플릿에 두지 않는다 |
| Route 53 호스팅 영역 `nc2030.com` | 상용 calc와 공유. 레코드는 external-dns·앱 스택이 만든다 |
| 비용 배분 태그 활성화, vCPU 할당량 | 계정 설정, 한 번 |
| GitHub 조직 배포 키 정책 | AWS 밖 |

**템플릿 때 정할 것**: CloudFront 비밀 헤더 값. CloudFormation은 SSM SecureString을 CloudFront 속성에 읽어 넣지 못한다 → (a) Secrets Manager로 옮겨 `{{resolve:secretsmanager:…}}`(월 약 0.4달러) 또는 (b) 배포 스크립트가 SSM 값을 읽어 `NoEcho` 매개변수로 넘김.

- 템플릿: `services/app-bird-3/aws/cfn/`(README에 스택·순서·가져오기 메모).

### 10-7. IaC 이후 운영 흐름 (2026-12-04, lab-D029)
**처음 한 번(손)**: 사람용 IAM·`aws login` 권한, SSM 비밀(`origin-verify`·`deploy-key`), 비용 태그 활성화·할당량, GitHub 배포 키 정책, CI·배포 역할, 보존 스택(`base`·`app-<앱>`·`app-<앱>-data`·`app-<앱>-edge`) 첫 배포(이미 있는 자원은 가져오기).

**켜기(버튼 하나, GitHub Actions 수동 실행)**
0. 보존 스택 배포(없는 것만 생성, 테이블 포함) → `check-keep.sh pre`(비밀·사람 권한이 없으면 중단) → 관리자 항목이 없으면 SSM `/app-bird-3/lab/admin`으로 등록(lab-D030)
1. `cluster` 스택 생성(EKS·노드·실행 템플릿·역할·Pod Identity), 약 20분
2. `aws eks update-kubeconfig`
3. `install.sh` → ArgoCD
4. ArgoCD가 깃에서 자동 배포: LB Controller → ALB(CloudFront 접두사 목록·비밀 헤더) / external-dns → `origin-<앱>` 레코드 / 앱 파드
5. `/api/health` 확인
- 첫 클러스터 때만 손으로: 첫 관리자 등록(lab-Q20) + 해시를 SSM에 보관. 이후 테이블이 없어져도 자동 복구(lab-D030).

**끄기(버튼 하나)**
1. Ingress 삭제 → ALB·DNS 레코드 정리
2. ALB 0개 확인(남으면 중단)
3. `cluster` 스택 삭제
- 남는 것: VPC·엔드포인트·역할(0원), 테이블·ECR(사용량만), S3·CloudFront·인증서(거의 0원, 화면은 열리고 `/api`만 오류 → lab-Q06).

**가끔**
| 상황 | 할 일 |
|---|---|
| 코드 변경 | push → 이미지 CI → ArgoCD 자동 |
| 앱 추가 | `add-app.sh` → push → 앱 스택 배포(도메인 규칙 lab-Q31) |
| 앱 삭제 | `remove-app.sh` → push → 앱 스택 삭제 |
| 비밀 값 교체 | SSM → CloudFront 헤더 → `install.sh` 재실행(손, runbook 4-6 D) |

**GitHub Actions로 옮길 때(2026-12-09 검토, 사용자 확인): 구조는 그대로, 채울 것 다섯 가지**
- 이미 맞춰진 것: `up.sh`·`down.sh` 단계별·입력 없음, 값은 `settings.yaml`·`app.yaml`(저장소 맨 위 기준, CloudShell 전용 경로 없음), 비밀은 SSM(Git에는 위치만), 템플릿에 배포 역할용 EKS 접근 항목(`DeployRoleName` ← `settings.yaml` `cluster.deployRole`, 지금 null), `check-keep pre·post`·남으면 멈춤, 클러스터 안은 ArgoCD pull.
| # | 채울 것 | 이유 |
|---|---|---|
| 1 | 배포 역할 `app-bird-3-deploy`(GitHub OIDC, 이 저장소 main·수동 실행만) | 지금은 CloudShell 사용자 `lab` 권한. CloudFormation·EKS·EC2·IAM PassRole·SSM 읽기·Route53 읽기 등. **가장 큰 일** |
| 2 | 워크플로 `app-bird-3-up.yml`·`app-bird-3-down.yml` | 수동 실행, 도구 설치(kubectl·Python yaml), `concurrency`로 켜기·끄기 동시 실행 막기 |
| 3 | 실패 대처 | 끄기가 중간에 멈추면 비용 계속 → 실패 알림 + 자동 끄기 예약(lab-Q34: 만료 시각 태그, 30분마다 확인) |
| 4 | base 스택은 손(CloudShell) 유지 | base는 IAM 역할을 만듦 → 배포 역할에 IAM 생성 권한을 주지 않게 Actions는 `--from data`(또는 `--from cluster`)만 |
| 5 | EKS API 공개 범위 | 러너 IP가 매번 바뀌어 IP 허용으로 막기 어려움 → 그대로(IAM 인증) 또는 보안을 올릴 때(lab-Q35 ②) |
- 시간·비용: 켜기 약 25~30분, 끄기 약 15~20분(대부분 스택 대기). 비공개 저장소라 Actions 무료 시간에서 빠짐(하루 1번 켜고 끄면 월 약 25시간).
- 예상 작업: 반나절~하루 + 켜기·끄기 시험 1번. ArgoCD 부모 Application(3장)과는 독립: 어느 쪽이 먼저여도 같고, 부모를 넣으면 `down.sh` apps 단계만 함께 고침.

### 10-8. 자원 분류와 켜기·끄기 때 남는 것 (2026-12-04)
분류: **A** 무료 유지 / **B** 보존(데이터) / **C** 클러스터와 함께 / **D** 남을 위험(순서·확인 필요)

| 자원 | 분류 | 비용(대략) | 켤 때 | 끌 때 |
|---|---|---|---|---|
| 사람용 IAM(`lab`·그룹·정책) | A | 0 | 그대로 | 남음 |
| IAM 역할(클러스터·노드·lab·LBC·external-dns·CI) | A | 0 | 그대로 | 남음 |
| VPC·서브넷·S3/DynamoDB 엔드포인트 | A | 0 | 그대로 | 남음 |
| 실행 템플릿 `app-bird-3-node` | A | 0 | 노드가 사용 | 남음 |
| 인증서(서울 `origin-lab`, us-east-1 `lab`) | A | 0 | LBC·CloudFront가 사용 | 남음 |
| SSM 비밀(`origin-verify`·`deploy-key`) | A | 0 | `install.sh`가 읽음 | 남음 |
| Route 53 영역 `nc2030.com`(상용과 공유) | A | 월 0.5달러(기존) | 그대로 | 남음 |
| 예산·비용 태그 설정 | A | 0 | 그대로 | 남음 |
| DynamoDB `app-bird-3-data` | B | 사용량만 | 앱이 사용 | 남음(삭제 방지) |
| ECR `app-bird-3/lab` | B | 용량만 | 노드가 받음 | 남음 |
| S3 프런트 | B | 월 몇 원 | 그대로 | 남음(화면 열림) |
| CloudFront `app-bird-3-lab` | B | 요청만 | `/api` 정상 | 남음(`/api` 오류, lab-Q06) |
| EKS 컨트롤 플레인 | C | 시간당 0.10달러 | 생성 | 삭제 |
| 노드 EC2 c7g.large·디스크·공인 IP | C | 시간당 약 0.085달러 | 생성 | 삭제 |
| Pod Identity 연결·접근 항목 | C | 0 | 생성 | 삭제 |
| 클러스터 안 프로그램(ArgoCD·LBC·external-dns·앱) | C | 노드에 포함 | 생성(ArgoCD가 깃에서) | 삭제 |
| ALB + 공인 IP 2개 | D | 시간당 약 0.035달러 | LBC가 생성 | Ingress 먼저 지워야 삭제 |
| DNS 레코드 `origin-lab` | D | 0 | external-dns 생성 | Ingress 삭제 때 정리 |
| ALB 보안 그룹 | D | 0 | LBC 생성 | ALB와 함께. 남으면 VPC 정리 막힘 |
| 스택 삭제 실패 | D | 시간당 약 0.22달러 전부 | — | 실패 시 전부 남음 |
| Prometheus 디스크(7단계) | D | GB당 월 약 0.1달러 | 생성 | PVC 삭제해야 사라짐 |
| Karpenter 노드(8단계) | D | 노드당 시간당 0.08달러~ | 생성 | NodePool 삭제해야 사라짐 |
| EKS 로그 그룹(켤 경우) | D | 소량 | 생성 | 남음(보존 7일) |

- 켜 둔 동안 시간당 약 0.22달러(하루 약 5.3달러, 추정. 첫 클러스터 다음 날 Cost Explorer로 맞춘다). 꺼 둔 동안 B의 몇백 원.

### 10-9. 자동 켜기·끄기 검토 결과 (2026-12-04)
**대비됨**: ALB 주소 변경(CloudFront는 `origin-lab` 이름, external-dns 갱신) / 인증서 보존·호스트로 찾음 / 배포 순서(ApplicationSet retry) / Ingress 되살아남(selfHeal → ApplicationSet 삭제로 정리, runbook 4-4 F) / `install.sh` 컨텍스트 확인 통과 / 비밀은 SSM에서 다시 읽음.

**템플릿·워크플로에 넣을 것**
1. 접근 항목 2개(배포 역할, 사용자 `lab`). CloudFormation으로 만들면 만든 주체가 배포 역할이 된다.
2. 끄기 실패 감지: 스택 DELETE_FAILED 확인 + 마지막에 EC2·ALB·EKS 0개 확인, 아니면 실패로 알림.
3. 잊음 방지: 밤 자동 끄기 예약 + 예산 알림.
4. 동시 실행 금지(GitHub Actions `concurrency`).
5. EKS 버전 고정·지원 종료 전 갱신(연장 지원은 시간당 0.60달러).
6. 끄기 순서 고정: 앱 ApplicationSet → ALB 0개(시간 제한, 넘으면 중단) → 플랫폼 → (7단계 PVC, 8단계 NodePool) → 스택.
7. 점검: `services/app-bird-3/ops/check/check-keep.sh pre`(켜기 전: A·B가 다 있나) / `post`(끄기 뒤: A·B 남았나 + D 0개). 조회만 함. 워크플로의 첫 단계·마지막 단계로 넣는다.

### 10-10. 가용성 실험 (2026-12-05, 노드 1대·api 파드 2개)
실험 명령·결과 표·시간표는 `infra/experiments.md` 2026-12-05. 결과 요약: 파드 하나 지우기·배포 흉내(`rollout restart`)는 계속 200, 손으로 개수를 바꾸면 ArgoCD가 되돌림, **노드 1대를 갑자기 종료하면 약 2분 50초 끊김** 뒤 저절로 복구.

- 뜻: 파드 2개는 파드 고장·배포에는 효과가 있지만 **노드가 1대면 노드 고장 때 같이 끊긴다.**
- 실제 스팟 회수는 2분 전 알림이 있어 노드그룹이 미리 새 노드를 띄울 수 있다. 실험 4는 예고 없는 가장 나쁜 경우.
- 다음 판단(lab-Q32): 노드 2대 + 파드를 노드마다 나눠 배치(스팟 1대 더, 시간당 약 0.03달러)하면 노드 고장 때도 거의 안 끊긴다. lab은 지금 1대로 두고 8단계(Karpenter)에서 정한다.

### 10-11. 노드와 파드 배치 (사용자 2026-12-06)
**노드**(이름표는 노드그룹이 붙인다, `aws/cfn/cluster.yaml`)
| | 관리 노드 | 앱 노드 |
|---|---|---|
| 노드그룹·이름표 | `app-bird-3-platform`, `app-bird-3/pool=platform` | `app-bird-3-system`, `app-bird-3/pool=app` |
| 종류·개수 | t4g/m7g/m6g.medium 스팟 1대(`settings.yaml` `cluster.platformNodes`) | c7g/m7g/c6g.large 스팟 1~3대(`cluster.nodeTypes`·`nodeDesired`), 나중에 Karpenter |
| 성격 | CPU 적게·메모리 많이, 항상 떠 있음 | CPU 많이(계산), 부하 따라 늘어남 |

**파드**(파드가 nodeSelector로 이름표를 고른다. 지정하지 않으면 어느 노드로든 간다)
| 묶음 | 파드 | 배치 방법 | 설정 파일 |
|---|---|---|---|
| 모든 노드에 하나씩 | kube-proxy, vpc-cni, pod-identity-agent, (7단계) Alloy·node-exporter | DaemonSet | EKS 애드온 / 각 차트 |
| 노드마다 나눠서 | CoreDNS 2개 | topologySpread(DoNotSchedule·minDomains 2·matchLabelKeys), 두 노드그룹 뒤에 생성 | `cluster.yaml` CoreDns |
| 관리 노드 | ArgoCD, LBC, external-dns, (7단계) Prometheus·Grafana·kube-state-metrics·Loki | `nodeSelector: app-bird-3/pool: platform` | `cluster/argocd/values.yaml`, `cluster/platform/<부품>/values.yaml` |
| 앱 노드 | 앱 파드(lab api 2개) | `nodeSelector: app-bird-3/pool: app` | `cluster/apps/<앱>/base/03-deployment.yaml`, `add-app.sh` 템플릿 |
- 관리 노드 메모리(약): ArgoCD 600MB, LBC 130MB, external-dns 50MB, Prometheus 500~800MB, Loki 300MB, Grafana 150MB, 그 밖 100MB → 약 1.8~2.1GB / 쓸 수 있는 약 3.3GB.
- **노드가 사라지면**: 관리 노드 → ArgoCD·LBC·external-dns·관측이 몇 분 멈추지만 **서비스는 정상**(ALB·레코드는 AWS에 남고, 요청은 ALB→앱 파드로 바로 감. LBC가 없는 동안 앱 파드가 바뀌면 ALB 대상 목록이 늦게 고쳐짐 → 그동안 배포하지 않기). 앱 노드 → 서비스 약 3분 끊김(10-10장 실험 4).
- **CoreDNS는 노드마다 필요 없다**: 파드는 공용 주소(`kube-dns` 서비스)로 묻고 어느 노드의 CoreDNS로든 연결된다. 2개를 다른 노드에 두는 것이 핵심(관리 노드가 사라져도 앱이 DynamoDB 등 이름을 찾음). 처음 설정(ScheduleAnyway)은 관리 노드가 바뀔 때마다 한쪽으로 몰려서 DoNotSchedule·minDomains로 바꿨다(10-12장). 노드가 많아지면 애드온 autoScaling, 요청이 아주 많으면 NodeLocal DNSCache(노드마다 캐시) — lab은 불필요.
- **nodeSelector의 한계**: 파드 쪽 규칙이라 지정을 빠뜨린 파드는 아무 노드로 간다. 노드 쪽에서 막으려면 taint(+ 허용할 파드에 toleration) — Karpenter(8단계)에서 같이 정한다. 그 전에는 "모든 Deployment에 `app-bird-3/pool`" CI 검사를 고려.
- 바꾸는 곳: 노드 종류·개수 `settings.yaml` → `up.sh --only cluster` / 파드 배치·수·자원 각 values·Deployment → main 병합(ArgoCD) / CoreDNS 배치 `cluster.yaml` → `up.sh --only cluster`.

### 10-12. 노드 분리 첫 실행과 관리 노드 끄기 실험 (2026-12-06)
첫 실행 확인과 "관리 노드 갑자기 종료" 실험의 명령·결과는 `infra/experiments.md` 2026-12-06 실험 1·2. 결과 요약: 파드 배치는 의도대로, LBC 인증서 자동 맞춤이 처음 실제로 동작, **관리 노드를 갑자기 종료해도 서비스는 끊김 없이 200**(새 관리 노드 약 1~2분 뒤 Ready). 노드 분리의 목적이 확인됐다(앱 노드 1대 구조의 2분 50초 끊김과 대비). 다만 CoreDNS가 앱 노드로 몰리는 문제가 드러났다(아래).

**CoreDNS가 한 노드로 몰림**
- 원인: 관리 노드가 바뀌는 동안 쫓겨난 CoreDNS가 남은 앱 노드로 갔다. 설정이 `ScheduleAnyway`(고르게, 안 되면 아무 데나)라 그대로 뜨고, 쿠버네티스는 이미 뜬 파드를 다시 퍼뜨리지 않는다.
- 그때 손으로 푼 방법: `kubectl -n kube-system rollout restart deploy/coredns`(서비스 영향 없음).
- 요구(사용자): 노드가 2대 이상이면 반드시 나뉘어 있을 것. 노드 1대일 때는 1개든 2개든 상관없음. 도구(descheduler 등)는 쓰지 않는다.
- 비교한 안: ① 몰린 뒤 다시 나누는 기능은 쿠버네티스에 없다(이미 뜬 파드는 안 옮김) → descheduler나 직접 만든 CronJob이 필요해 제외 ② topologySpread `DoNotSchedule`+`minDomains: 2` → 동작은 맞지만 애드온 업데이트로 파드가 바뀔 때 옛·새 파드를 섞어 세서 다시 몰릴 수 있다(`matchLabelKeys` 추가 필요), 설정이 복잡 ③ 필수 반-친화(같은 노드에 kube-dns 둘 금지) → 동작은 같지만 애드온 기본 affinity를 통째로 대체해 기본값(linux·amd64/arm64)까지 다시 적어야 해서 설정이 길다 → ②에 `matchLabelKeys`를 더한 안을 채택(사용자).
- **채택(`cluster.yaml` CoreDns)**: 처음 설정에서 세 값만 바뀜.
  | 값 | 이전 | 바뀐 | 동작 |
  |---|---|---|---|
  | `whenUnsatisfiable` | `ScheduleAnyway` | `DoNotSchedule` | 개수 차이가 1을 넘으면 띄우지 않고 Pending |
  | `minDomains` | 없음 | `2` | 노드가 1대여도 빈 칸(0개)이 하나 더 있다고 계산 → 한 노드에 둘을 못 둠 |
  | `matchLabelKeys` | 없음 | `[pod-template-hash]` | 같은 버전 파드끼리만 셈 → 애드온 업데이트 때도 몰리지 않음 |
  - 노드 사라짐(1대) → 1개 Running·1개 Pending / 새 노드 Ready → Pending이 거기 뜸 = 저절로 분배 / 업데이트 → 새 파드끼리 나뉨 / 평소 → 노드마다 1개.
  - 애드온 스키마(v1.14.7-eksbuild.42)는 `topologySpreadConstraints`를 배열로만 검사(안쪽 필드는 그대로 통과), 쿠버네티스 1.37은 세 필드 모두 정식 지원. 애드온 기본 affinity(linux·amd64/arm64, 되도록 다른 노드)는 그대로 남는다.
- 확인(2026-12-08, `infra/experiments.md` 실험 11): 관리 노드 종료 → CoreDNS 새 파드가 앱 노드로 가지 않고 새 관리 노드를 기다렸다가 노드마다 1개로 복귀.
- CoreDNS 자원은 작다(요청 메모리 70Mi·CPU 0.1, 실제 20~40Mi). EKS 애드온은 DaemonSet(노드마다 하나)을 지원하지 않는다. 노드가 많아지면(Karpenter) 애드온 autoScaling·NodeLocal DNSCache를 그때 검토.

### 10-13. 관측 1차 설치 확인과 부하 시험 (2026-12-06)
실험 명령·결과는 `infra/experiments.md` 2026-12-06 실험 3~9. 여기에는 설계 판단만 둔다. 1차 부하 시험(`POD_MAX_SYNC` 1): 계산 1건 약 7.3~8.2초·파드당 약 1코어·메모리 √b 비례(10조 약 52MiB), **동시 2개에서 일부 503 busy**.

- 503 원인: 앱 규칙(`app-bird-2/pod/src/main.rs`) — 동기 계산은 파드마다 `POD_MAX_SYNC`(=1)개, 넘으면 줄 세우지 않고 바로 503. ALB 기본 분배(돌아가며)는 파드가 바쁜지 보지 않아, 다른 파드가 비어 있어도 바쁜 파드로 보냈다(200 바로 다음 요청이 503). `x-cache: Error from cloudfront`는 원본이 준 오류라는 뜻.
- 조치 1(사용자): Ingress `target-group-attributes`에 `load_balancing.algorithm.type=least_outstanding_requests`(처리 중 요청이 가장 적은 파드로). ALB 대상 그룹까지 반영 확인.
- **결과: 효과 없음**(재시험 12번 중 4번 503, 실험 4).
- 이유(확인 + 추론): ALB는 자원으로는 1개지만 **노드가 가용 영역마다 1대**(가용 영역 2곳, 확인 명령은 실험 4). CloudFront가 두 노드로 나눠 보내고, "처리 중 요청 수"는 **노드마다 따로** 세서(추론, 증명하려면 ALB 액세스 로그) 동시에 온 두 요청이 같은 파드로 갈 수 있다. → 분배 방식만으로는 "빈 파드가 있는데 503"을 못 막는다. 요청이 많을 때 평균적으로 고르게 하는 효과는 있어 설정은 유지.
- 남은 선택지(lab-Q37, 미결정):
  | 안 | 내용 | 고려 |
  |---|---|---|
  | 앱이 잠깐 기다리기 | 자리가 없으면 몇 초(예: 2초) 기다렸다가 그래도 없으면 503 | 효과 가장 확실, app-bird-2 코드 수정(원래 설계는 "줄 세우지 않음") |
  | 클라이언트 재시도 | 화면이 503 busy면 짧게 쉬고 한두 번 다시 | 화면 코드, 서버 부하 그대로 |
  | `POD_MAX_SYNC` 2 | 파드 하나가 동기 계산 2개 동시 | 아래 |
  | 그대로 | 동시 요청 > 파드 수면 503은 원래 의도 | "빈 파드 있는데 503"은 남음 |
- `POD_MAX_SYNC` 2의 대가: ① CPU — 계산 1건 = 1코어, 파드 상한 2코어라 파드 안에선 들어가지만 앱 노드(c7g.large)가 2코어라 파드 2개 × 2 = 4개가 동시에 돌면 1건 8초 → 약 16초. 앱의 "예상 50초 넘으면 거절"은 1개 기준 추정이라 몰릴 때 실제가 더 길 수 있음 ② **메모리** — 동기 최대 약 110MB × 2 + 작업(`POD_MAX_JOBS=1`) 최대 약 160MB = 약 380MB > 상한 330Mi → OOMKilled 위험, 올리면 상한 약 512Mi도 같이(노드 4GiB에 파드 2개 들어감). lab 규모면 "2 + 상한 512Mi"가 가장 간단.
- ~~보류(제안만): CPU requests 500m → 1, 메모리 requests 330Mi → 200Mi~~ → 아래 확정으로 대체.

**확정(사용자 2026-12-06, lab-Q37)** — 기준: **받은 요청은 처리하고, 처리할 수 없는 요청은 즉시 거절**. 노드 1대(c7g.large) 안에서 최선을 찾고, 그 이상은 SQS·Karpenter로 넘긴다.
| 항목 | 값 | 바꾼 곳 |
|---|---|---|
| `job.maxSeconds` | 300(그대로) | — |
| `api.timeoutSec` | 50 → 35 → **33**(실측 0.45 반영) | `build/config/lab-overrides.yaml` → `make-settings.sh` → `settings.lab.json` |
| `POD_MAX_SYNC` / `POD_MAX_JOBS` / `POD_MAX_QUEUE` | 1/1/3 → **3/1/1** | `cluster/apps/lab/base/03-deployment.yaml` |
| CPU 요청 / 상한 | 500m/2 → **700m**/2 | 같은 파일 |
| 메모리(요청 = 상한) | 330Mi → **550Mi** | 같은 파일 |
| 노드 | 작업 300초를 지키려면 온디맨드 기준(스팟 회수 예고는 2분 고정) | 지금은 스팟, 8단계 NodePool에서 |

값끼리의 관계(묶음):
1. **처리 용량**: 노드당 파드 = 남는 CPU(약 1.68) ÷ CPU 요청(0.7) = 2 → 3번째는 Pending(Karpenter 연결 고리). 노드당 자리 = 파드 2 × (동기 3 + 비동기 1) = 8, 제 속도는 코어 수 2 → 최악 4배 느림.
2. **응답 시간**: `api.timeoutSec` × 실제/예상 × 최악 배수 < CloudFront `OriginReadTimeout` 60. 실제/예상은 처음 b≈10조에서 0.4로 쟀으나 AWS 경계 시험(20조 13.1초, 25조 15.3초, 30조 400 거절)에서 **약 0.45** → 35면 약 63초로 넘음 → **33으로 낮춤**(사용자 2026-12-06): 33 × 0.45 × 4 ≈ 59초.
3. **메모리**: 상한 ≥ 동기 수 × 동기 최대(기준 33초 → b 약 25조 → 약 81MB) + 비동기 최대(b 100조 약 160MB) + 대기(약 10MB) ≈ 415MB < 550Mi.
4. **종료**: `POD_DRAIN_SECONDS` = `job.maxSeconds` + 20 = 320, 유예 = +10 = 330. 실행 중 계산만 기다리고 **대기 작업은 즉시 실패 통보**(lab-Q17 — 다 기다리면 (대기+1)×300초라 불가, 바로 알려야 사용자가 다시 접수). 실행 중인 게 없으면 바로 종료.
5. **확장(8단계)**: KEDA 목표 "파드당 동시 계산(동기+비동기) 1" → 파드 수 = 전체 동시 계산 수(비율이라 계속 늘어남, 완충 덕에 측정값이 목표를 넘어 단계마다 커짐), 보조 기준 503 발생, 상한 `maxReplicaCount`, 줄이기는 몇 분 기다린 뒤 하나씩.

노드 1대 안 배치 비교: 파드 1 × 동기 6(배포 때 0개 → 중단) / **파드 2 × 동기 3(채택: 배포 중 유지, 몰림 흡수, 작업 2 = 코어 2, 60초 안, Pending 연결)** / 파드 3 × 동기 2(작업 3개로 CPU 경쟁·몰림 503↑·Pending 연결 깨짐) / 파드 2 × 동기 2(안전하지만 받는 양↓). CPU는 거의 다 쓰고 메모리는 약 1.9GiB 남음(계산이 CPU에 묶임 → c7g 선택이 맞음).

**이 설정으로 커버 못 하는 것 → SQS·Karpenter(lab-Q26·Q32)**: 종료 때 대기 작업 취소, 늘린 파드가 기존 대기를 못 가져감, 오래 몰려 작업이 느려지면 "멈춘 작업" 규칙(360초)·drain(320초) 초과, ALB 몰림 503, 스팟 회수 2분, 노드 한계를 넘는 요청.
- 적용·확인(2026-12-06 두 번째 켬, 아래 "확인 결과")

확인 결과(2026-12-06, 확정값 적용 후): 명령·전체 표는 `infra/experiments.md` 2026-12-06 실험 5~9. 설계에 쓰는 결론만:
- 바로 계산 실제/예상 시간 **약 0.45**(20조 13.1초, 25조 15.3초, 30조 400 거절) → `api.timeoutSec` 35면 최악 약 63초 > 60 → **33으로 낮춤**.
- 동시 4 × 4회 **503 0건**, 약 2배 느려짐(한 파드에 3개 몰리면 24.5초). ALB 몰림은 여전.
- 작업: 한 IP 연속 접수는 202·503·429로 모두 즉시 응답, 대기열 이어받기 정상, 100조 41.7초·90조 38.8초(혼자). 시험할 때는 CloudFront 캐시를 피해 b를 바꿔야 함.
- 작업 중 파드 교체: 실행 중 작업은 끝까지 마침(배포 때 보호). 교체 중 약 30초는 받는 파드 1개.
- 502: 켠 직후 CloudFront `OriginDnsError`. origin 레코드가 생기기 전 받은 "없음"을 SOA TTL(900초)만큼 기억해서. SOA TTL·최솟값 60으로 줄임(lab-Q38, 실험 32).
- 설정(`build/config`)을 바꾸면 화면 배포도 수동 실행 필요(lab-Q39). 화면은 `too_long_for_sync`면 자동으로 비동기 작업으로 보냄.

### 10-14. metrics-server 설치, 동시 계산별 CPU 실측, KEDA 1차 설정 (2026-12-08)
실험별 명령·전체 결과는 `infra/experiments.md` 2026-12-08. 여기에는 설계에 쓰는 결론만 둔다.

**동시 6(작업 2 + 바로 계산 4) 실측**: 바로 계산 13·19·26초(2·3·4배), 작업 약 95초. 파드 둘이 노드 코어를 반씩 나눠, 느려지는 정도는 **파드 안 계산 수**로 정해진다(작업 1 + 바로 1·2·3 → 2·3·4배). 최악 4배가 노드 동시 6에서도 나오지만 파드당 칸(SYNC 3 + JOBS 1)이 상한이라 4배를 넘지 않아 33 × 0.45 × 4 ≈ 59초 < 60초는 그대로 맞다.

**metrics-server**(사용자 2026-12-08): EKS는 기본 설치가 아니다. `cluster/platform/metrics-server`(차트 3.14.0, 관리 노드 1개, 요청 48Mi)로 추가 → `kubectl top` 동작, HPA·KEDA `cpu` 기준 사용 가능. 값은 kubelet(cAdvisor)의 지금 CPU·메모리뿐이고 저장하지 않는다(기간 보관은 Prometheus).

**실험 결론**(실험 2~5)
- 켤 때 앱 노드가 스팟 재조정 권고로 한 번 교체됨(노드 그룹이 새 노드를 먼저 띄움, 영향 없음). 노드 이벤트는 Loki에 남지만 alloy-events가 뜨기 전 첫 몇 분 이벤트는 놓친다.
- 껐다 켜도 이전 클러스터 로그가 S3에서 조회된다. 끄기 직전까지 남는지는 다음에 MARKER로 확인.
- 동시 계산 1·2·3·4개: 6.2·6.3·약 9(6.5~12.4)·12.8초. **느려지기 시작 = 노드 동시 3개**(코어 2개). 2개부터 노드 CPU 2,000m·파드 평균 약 140%(요청 700m 대비)로 같아 **CPU로는 2·3·4개를 구분 못 함**. 503 0건, 메모리 파드당 최대 133Mi.
- 받는 양과 속도: 가장 무거운 바로 계산(예상 33초 → 실제 약 15초) 기준 4배여도 약 59초 < CloudFront 60초.

**KEDA 1차 설정(사용자 2026-12-08 확정)** — `cluster/platform/keda`(차트 2.21.1, 관리 노드, operator·metrics apiserver·webhook 각 1개) + `cluster/apps/lab/base/06-scaledobject.yaml`
| 항목 | 값 | 이유 |
|---|---|---|
| 기준 | 파드 평균 CPU **100%**(요청 700m 대비) | = 노드 계산 2개 이상(코어 꽉 참), 느려지기 한 단계 전. 꽉 찬 상태 약 140% → 2개면 3개로 |
| 늘리기 | **60초 지속** 뒤, 한 번에 최대 2개(60초마다) | 짧은 몰림 무시, 노드 하나 분량씩 |
| 줄이기 | **7분** 낮게 유지 뒤 **5분에 1개** (처음 10분, 사용자 2026-12-08 7분으로) | 작업 최대 300초보다 길게, 출렁임 방지 |
| 최소 / 최대 | **2 / 6** | 최소 2 = 이전 `replicas: 2`의 뜻. 최대 6은 미리 둠 |
| 확인 주기 | 15초 | KEDA 기본 |
| 종료 보호 | 기존 유예 330초·preStop 10초 그대로 | 줄일 때 진행 중 계산·작업 마무리 |
- **Git의 `replicas` 삭제**: 남겨 두면 ArgoCD(selfHeal)가 HPA가 바꾼 개수를 2로 되돌려 서로 다툰다. 개수 대신 규칙(ScaledObject)을 Git에 둔다(ArgoCD 권장 방식). `ignoreDifferences`는 Git에 실제와 다른 숫자가 남아 쓰지 않음.
- **Karpenter 전 동작**: 3개째부터 노드 자리가 없어 Pending(비용 0, 요청 안 받음, ALB 대상 아님). 기존 2개는 그대로. 그동안 ArgoCD `lab`이 Progressing → 10분 넘으면 Degraded로 보일 수 있고 `FailedScheduling` 이벤트가 Loki에 남는다 → Karpenter 근거. Karpenter가 오면 바로 노드를 띄운다(그때 최대값 재검토).
- **CPU 천장과 늘어나는 폭(실험 10)**: 노드 1대에서 파드 평균 CPU는 약 140%가 한계(코어 2개를 파드 2개가 반씩, 1,000m ÷ 요청 700m). 그래서 한 번에 2 → 3개까지만 늘고, Pending 파드를 0%로 쳐서 평균 약 93%가 되어 3에서 멈춘다. 목표를 넘고 약 75초 뒤 늘었다. Karpenter가 노드를 더하면 단계적으로 늘어난다. 몰린 정도에 비례해 늘리려면 앱 수치(lab-Q24).
- **"동시 6 전에 새 노드 파드"는 CPU로 보장 못 함**: CPU는 2개 이상인지만 안다. 예상 지연 = 60초 + KEDA 15~30초 + 스팟 노드 60~90초 + 이미지·준비 20~40초 ≈ 3~3.5분. 그사이 몰려도 60초 안 처리(최악 4배)로 맞춰 둠. 정확히 "동시 4에서 늘리기"는 앱 수치(lab-Q24) 필요.
- **적용 결과(실험 9)**: KEDA 설치 전에 `replicas` 삭제가 먼저 반영돼 파드가 5초 동안 1개였다가 HPA가 2로 되돌림(요청 없어 영향 없음). 이제 KEDA는 켤 때 함께 뜨므로 재발하지 않는다. `projects.yaml`은 `install.sh`만 적용하므로 켜진 클러스터에 저장소·네임스페이스를 더하면 손으로 `kubectl apply`.
- 적용 순서 주의: `replicas`를 지운 커밋이 적용되는 순간 잠깐 1개가 될 수 있어 ScaledObject를 같은 커밋에 둔다. KEDA CRD가 없으면 `lab` 동기화가 실패하고 재시도하므로 KEDA(platform)가 먼저 떠야 한다.

**관리 노드 갑자기 종료 재시험(실험 11)**: 서비스 끊김 0, CoreDNS 재배치 정상, HPA는 metrics-server가 없는 동안 파드 수 유지, **Loki 로그 유실 0**(종료 절차 중 `flush_on_shutdown`으로 S3에 올림 + 앱 노드 Alloy 재시도). 전원이 갑자기 나가는 장애는 종료 절차가 없어 최대 약 20분 유실 한계는 그대로.

**502 재현 시험 2회째(lab-Q38)**: 90초 쉰 뒤 동시 4 × 4회 16건 모두 200, 재현 안 됨(실험 6).

### 10-15. 값 일치: `settings.yaml` 값이 어디로 가고 어떻게 맞추나 (lab-D032, 2026-12-08)
목적(사용자): `settings.yaml`은 공통값을 모아 빠뜨리지 않고 일치성을 높이려는 것. 그래서 기준 값마다 "맞추는 경로"를 하나씩 정하고, 경로가 없으면 넣지 않는다.

| 값 | 기준 | 복사된 곳 | 맞추는 경로 | 어긋나면 |
|---|---|---|---|---|
| `network.*`, `cluster.*`, `tags` | `settings.yaml` | CloudFormation 매개변수 | ① `up.sh`가 켤 때마다 넘김 | — |
| 앱 도메인·영역·비밀 헤더 SSM 위치 | `app.yaml` | 앱 스택, `install.sh` | ① `up.sh`·`install.sh`가 읽어 넘김 | — |
| `networkPolicy`, 앱 `allowFrom` | `settings.yaml`, `app.yaml` | `base/05-networkpolicy.yaml`, 앱 README 구성 칸 | ② `config.py gen` + check "최신인가" | — |
| `appDefaults.web.hostedZoneId` | `settings.yaml` | `platform/external-dns/values.yaml` `--zone-id-filter` | ③ `config.py check` | 레코드가 안 생김 |
| `region` | `settings.yaml` | LBC·external-dns·Loki `values.yaml`, 앱 `AWS_REGION` | ③ `config.py check`: `cluster/` 아래 yaml의 AWS 리전이 모두 같은지(앱 화면 문구 `settings.<앱>.json`은 제외) | ALB·S3 실패 |
| `web.originDomain` | `app.yaml` | 앱 Ingress `host`, external-dns `hostname` 주석 | ③ `config.py check` | 인증서·DNS가 다른 이름 → `/api` 끊김 |
| 플랫폼 부품 자리(관리 노드) | 규칙 | `platform/*/values.yaml` `nodeSelector` | ③ `config.py check` 누락 검사. 노드마다 도는 부품은 `component.yaml` `allNodes: true`(alloy, aws-node-termination-handler) | 앱 노드 자리를 차지 |
| Loki 버킷 이름 | base 스택이 만든 버킷(이름에 무작위 꼬리) | `platform/loki/values.yaml` | `check-keep pre`(AWS를 봐야 앎) | 로그가 저장되지 않음 |
| Karpenter NodePool·EC2NodeClass | `settings.yaml`(8단계에서 키 추가) | 생성 파일 | ② `config.py gen` | — |

두는 것(경로 없음, 일부러): Git 저장소 주소(ArgoCD 파일 3개·`install.sh`, 바뀔 일 없음), 노드 라벨 이름(10여 곳, 바뀔 일 없음 → 누락 검사만), 파드 CPU·메모리·KEDA 최소·최대(`03-deployment.yaml`·`06-scaledobject.yaml` 한 곳이 기준, 앱이 늘면 `app.yaml`로), 차트 `values.yaml` 나머지.

보장 범위: `check`는 **Git 파일**만 본다. Git → 클러스터는 ArgoCD(Synced·자동 되돌림), `settings.yaml` → AWS는 `up.sh`가 켤 때 맞춘다. 켜져 있는 동안 콘솔에서 직접 바꾼 것(드리프트)은 보지 않는다.

확인(2026-12-08): 실제 저장소 `check` 통과. 복사본에 일부러 틀린 리전(LBC `eu-west-1`), 틀린 Ingress 이름(`origin-xx`), KEDA `nodeSelector` 삭제를 넣으니 세 가지 모두 ❌로 잡음. `check-keep` 문법 검사 통과(Loki 비교는 다음 `check-keep pre`에서 실제 확인).

### 10-16. Karpenter 1차 (8단계, lab-D033, 2026-12-08 코드 준비)
목적: KEDA가 늘린 3번째 파드부터 자리가 없어 대기(Pending)하던 것(실험 10)을 풀어, "노드 하나가 할 수 있는 만큼 하고, 넘치면 늘린다"를 완성한다.

동작: KEDA가 파드를 늘림 → 자리가 없어 대기 → Karpenter가 규칙 안에서 앱 노드(스팟)를 띄움(1분 남짓) → 파드가 올라감. 부하가 줄면 KEDA가 파드를 줄이고, Karpenter 노드가 비거나 덜 쓰이면 5분 뒤 파드를 남는 자리(노드그룹 노드 포함)로 옮기고 그 노드를 지움.

| 결정 | 값 | 이유 |
|---|---|---|
| 기존 앱 노드그룹 | 그대로 1대 | 지금 구조를 거의 건드리지 않고 "3번째 파드 대기"가 풀리는지 바로 잼 |
| 노드 종류 | `cluster.nodeTypes` 따름(c7g·m7g·c6g large), 스팟, arm64 | 사용자: xlarge 뺌. 같은 크기라 파드 수 계산이 같음, 값은 한 곳(lab-D032) |
| CPU 상한 | 4코어 | large 2대 → 앱 파드 2 + 4 = 6 = KEDA 최대 |
| 합치기 | **WhenEmptyOrUnderutilized, 5분**(처음 WhenEmpty, 사용자 2026-12-08 바꿈) | 빈 노드를 지우고, 덜 쓰인 Karpenter 노드의 파드는 다른 노드(노드그룹 포함) 남는 자리로 옮긴 뒤 지움. 상태가 5분 그대로일 때만, 한 번에 1대. 스팟끼리 바꾸기는 기본값이 꺼져 있어 지우기만 |
| 앱 파드 자리 | 노드그룹 노드 선호(`eks.amazonaws.com/nodegroup In [app-bird-3-system]`, preferred. 처음 쓴 `karpenter.sh/nodepool DoesNotExist`는 Karpenter가 파드를 무시해 늘리기를 막아 12-09 바꿈, 실험 15) | 자리가 있으면 노드그룹 먼저 → 옮기는 일 자체가 줄어듦. 강제가 아님 |
| 스팟 중단 알림(SQS·EventBridge) | 안 씀(A안) | 늘리고 줄이는 데 필요 없음. 중단 예고는 termination-handler(DaemonSet이라 Karpenter 노드에도 자동) |

만든 것:
| 곳 | 무엇 |
|---|---|
| `aws/cfn/base.yaml` `KarpenterRole` | 역할 `app-bird-3-karpenter`(Pod Identity). 정책은 공식 1.15.4 정책 5개를 하나로(SQS 정책 뺌), 원본 `aws/iam/pod-karpenter-policy.json`, `check-cfn.py`가 비교. 출력 `app-bird-3-karpenter-role` |
| `aws/cfn/cluster.yaml` `KarpenterIdentity` | Pod Identity 연결 `karpenter/karpenter` |
| `cluster/platform/karpenter/` | 차트 1.15.4(OCI `public.ecr.aws/karpenter`), 컨트롤러 1개 관리 노드. `manifests: true` |
| `cluster/platform/karpenter/manifests/nodepool.yaml` | `config.py gen`이 만듦: EC2NodeClass(노드 역할 `app-bird-3-eks-node`, AL2023 최신, 서브넷 `karpenter.sh/discovery`, 보안 그룹 `aws:eks:cluster-name`, IMDSv2·홉 1, 태그 `Service`·`Env`·`karpenter.sh/discovery`) + NodePool(라벨 `app-bird-3/pool=app`, 위 결정) |
| `cluster/argocd/appset-platform.yaml` | `manifests: true`면 `manifests/`도 같은 Application으로(templatePatch, sprig `hasKey`) |
| `cluster/argocd/projects.yaml`, `install.sh` | 차트 저장소·`karpenter` 네임스페이스 허용, OCI 저장소 등록(공개, 자격 증명 없음) |
| `ops/down.sh` `karpenter` 단계 | ALB 다음, 스택 전에: nodeclaim 삭제 → Karpenter EC2 0개까지 기다림(남으면 멈춤, lab-D011) |
| `ops/check/check-keep.sh` | 역할 `app-bird-3-karpenter` 유지 확인(A). "Karpenter EC2 0개"(D)는 태그 `karpenter.sh/discovery`로 찾음 |

확인(클러스터 없이): `config.py check`(생성 파일 최신 포함)·`check-cfn`·`check-paths`·`check-manifests common`·`cfn-lint` 통과. NodePool·EC2NodeClass를 공식 1.15.4 CRD 스키마로 검사해 통과(태그 제한 규칙 포함). ApplicationSet templatePatch를 Go 템플릿(sprig, missingkey=error)으로 렌더해 karpenter는 출처 3개, 다른 부품은 그대로임을 확인. 호환: Karpenter 1.15.x = 쿠버네티스 1.37(공식 호환 표).

적용 순서(AWS 반영은 사용자 허락 후): ① 메인 병합 ② `up.sh`(base에 역할 추가 → cluster에 Pod Identity → ArgoCD가 Karpenter·규칙 배포). 처음 `check-keep pre`는 역할이 아직 없어 `app-bird-3-karpenter` ❌ → `base` 단계부터 실행(`up.sh --from base`)하거나 그 항목만 예상된 실패로 본다.
시험 계획: 실험 10과 같은 부하 → 파드 3~6개, Karpenter 노드 1~2대, 상한 4코어에서 멈춤 → 부하 멈춤 → 파드 줄고 빈 노드 5분 뒤 삭제 → `down.sh`의 `karpenter` 단계 확인.

**스팟 회수 때 노드 종류별 차이와 합치기(사용자 2026-12-08 논의)**
| | 기존 앱 노드(관리형 노드그룹) | Karpenter 노드 |
|---|---|---|
| 재조정 권고(보통 몇 분 전) | 노드그룹 용량 재조정: 새 노드 먼저 → 비움 | 처리하는 쪽 없음(termination-handler 재조정 끔, SQS 없음) |
| 2분 예고 | termination-handler가 비움 | termination-handler가 비움 |
| 대신할 노드 | 노드그룹이 1대를 맞춤 | 대기 파드를 보고 Karpenter |

- 기존 노드가 2분 예고만 받고 회수되면 Karpenter 노드가 먼저 떠(약 1분) 파드가 그쪽으로 가고, 노드그룹의 새 노드는 빈다 → **합치기(WhenEmptyOrUnderutilized)가 5분 뒤 파드를 노드그룹 노드로 옮기고 Karpenter 노드를 지운다.**
- KEDA가 줄일 때 ReplicaSet이 노드그룹 쪽 파드를 먼저 지워도(파드가 몰린 노드 쪽을 먼저 지우는 경향) 같은 방식으로 정리된다.

**배포 때 Karpenter 노드가 잠깐 뜨는 것(사용자 2026-12-09, A안: 그대로 둠)**
- 배포 방식은 하나 내리고 하나 올림(`maxSurge: 0`, `maxUnavailable: 1`). 그래도 내려가는 파드가 사라질 때까지(preStop 10초 + 계산 마무리, 최대 330초) CPU 자리를 쥐고 있어 새 파드가 잠깐 대기 → Karpenter가 1초 안에 노드를 요청 → 예전 파드가 사라지면 새 파드는 노드그룹 노드로 가고(선호 규칙) Karpenter 노드는 빈 채 5분 뒤 Empty 정리. 12-09 실측 약 7분, 배포 1번에 1~2원.
- 바꾸지 않는 이유: Karpenter 판단 대기(`BATCH_IDLE_DURATION`·`BATCH_MAX_DURATION`, 기본 1초·10초)를 늘리면 부하로 늘릴 때도 그만큼 늦어지고, 파드 CPU 요청을 낮추면 노드당 파드 수 계산(lab-Q37)이 흔들림.
- 옮길 때 진행 중 계산은 정상 종료(최대 330초)로 끝까지, 대기열에서 시작 안 한 작업은 실패로 기록(lab-Q17, SQS lab-Q26에서 해결).
- AMI 교체(drift)는 Karpenter가 스스로 정하는 교체라 **새 노드를 먼저** 띄운 뒤 옛 노드를 비운다(SQS 불필요). 스팟 회수만 SQS가 있어야 미리 띄운다.
- 시험할 것: ① 기존 앱 노드를 콘솔에서 종료(회수 흉내) → 5분 뒤 파드가 노드그룹 새 노드로 옮겨지고 Karpenter 노드 삭제 ② KEDA 줄이기 뒤 Karpenter 노드 삭제.

## 11. 실습과 운영의 구분 (사용자 2026-12-09)
지금까지의 결정은 **비용 때문에 클러스터를 쉽게 끄고 켜는 실습** 조건에서의 답이다. 상시 **운영**으로 넘어갈 때 이 장을 할 일 목록으로 쓴다. 운영 쪽 항목은 실습에서 미리 만들지 않는다.

| | 실습(지금) | 운영(상시) |
|---|---|---|
| 목적 | 비용 0으로 끄고, 필요할 때 켜서 시험 | 끊기지 않고 계속 서비스 |
| 클러스터 | 켤 때마다 새로 만들고 끌 때 지움 | 한 번 만들고 유지, 고치며 씀 |
| 사람 | 켜 있는 동안 지켜봄 | 지켜보지 않는 시간이 대부분 |

| 항목 | 실습에서 | 운영에서 | 관련 |
|---|---|---|---|
| ArgoCD 맨 위(ApplicationSet·AppProject) | `install.sh`가 켤 때마다 apply → 지금 구조로 충분 | 켜 둔 채 고치므로 반영 누락 위험 → Git = 클러스터 비교 검사, 또는 부모 Application(3장) | lab-Q36 |
| 켜기·끄기 자동화 | 핵심(비용). GitHub Actions·자동 끄기(10-7) | 거의 안 씀. 재해 복구용 "다시 만들기" 절차로 | lab-D029, Q34 |
| 지우기 범위(lab-D036) | 기본은 비용 드는 것(cluster), 단계별·`--all` 선택 | `--to data`·`--all` 막음(데이터·도메인 보호) | lab-Q44 |
| IaC 도구(lab-Q45) | CloudFormation 주, Terraform은 cluster만 번갈아(학습) | 하나로 통일할지 다시 정함 | lab-Q45 |
| 끄기 때 로그 보존(`down.sh` logs) | 매번 일어남 → 필요 | 드묾(업그레이드·재구성 때) | lab-Q40 |
| 노드 | 스팟, 관리 노드 1대, 앱 노드 1대 + Karpenter | 관리 노드 2대 이상(다른 가용 영역), 앱 기본 노드 2대 이상, 일부 온디맨드, Loki 2개 | lab-Q32 |
| 예고 없는 노드 소실 | 시험으로 확인하는 수준 | 자동 복구·알림 | lab-Q42 |
| 스팟 회수 대응 | termination-handler(SQS 없음, A안) | 1분 공백이 문제면 SQS 중단 알림 | lab-D033 |
| 업그레이드 | 끄고 새 버전으로 켜면 끝 | 켜 둔 채 순서대로(EKS → 노드 AMI → 부품), 계획 필요 | lab-Q25 |
| 하루 계산 한도 | 시험 편하게 10배 | 실제 트래픽을 보고 다시 정함 | lab-D034 |
| 보안 | 보안 그룹 한 겹, EKS API 공개 + IAM 인증 | 사설 서브넷, API 접근 제한, NetworkPolicy, CI 검사 | lab-Q35 |
| 관측 | 켜 있을 때 사람이 봄 | 알림(Alertmanager)·대시보드 필수 | 7단계 |
| 배포 때 잠깐 뜨는 Karpenter 노드 | 그대로(1~2원) | 그대로(배포가 잦아지면 비용만 다시 봄) | 10-16 |

