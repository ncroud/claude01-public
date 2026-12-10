# 손으로 하기 가이드 (자동화와 1:1 대응)

같은 일을 두 가지 방법으로 할 수 있다. **자동**은 `ops/up.sh`·`down.sh`의 단계, **손**은 아래 절차(상세 명령은 `docs/services/app-bird-3/infra/runbook.md`).
섞어 쓰기: 손으로 할 단계만 `--skip <단계>` 하거나 `--pause`에서 `s`로 건너뛰고 아래 절차를 한다.

## 켜기
| 자동 단계 | 손으로 하는 방법 | 확인(둘 다 같음) |
|---|---|---|
| `check` | `bash ops/check/check-keep.sh pre` | `결과: 모두 통과(pre)` |
| `base` | 콘솔: VPC·서브넷·엔드포인트·역할 4개·실행 템플릿(runbook 4-4 A, 0-1) | check-keep A 항목 |
| `data` | 콘솔: DynamoDB(삭제 방지, TTL `expiresAt`), ECR(태그 변경 불가) + 수명 주기(아래 ECR) | check-keep B 항목 |
| `edge` | 콘솔 ACM us-east-1 인증서 요청 → DNS 검증(runbook 4-2) | 인증서 `발급됨` |
| `app` | 콘솔: 파드 역할, 원본 인증서, S3, CloudFront(정책·SPA 함수·비밀 헤더), Route 53(runbook 4-2, 4-6) | 화면 접속 |
| `cluster` | 콘솔 EKS 생성 → 애드온 → 노드그룹 → Pod Identity → 접근 항목(runbook 4-4 B~D) | 클러스터 `활성` |
| `kubeconfig` | `aws eks update-kubeconfig --name app-bird-3` → `kubectl get nodes` | 노드 `Ready` |
| `argocd` | `bash cluster/argocd/install.sh`(runbook 4-5) | 앱 Synced/Healthy |
| `admin` | `admin-set.py`로 관리자 등록(runbook 4-4) | 로그인 됨 |
| `verify` | `curl https://<도메인>/api/health` → 200, ALB 직접 curl → 종료 코드 28 | |

ArgoCD 없이 앱만 올려 보기(문제 분리용): `bash manual/tmp/tmp-apply.sh lab [태그]`.

## 끄기
| 자동 단계 | 손으로 하는 방법 |
|---|---|
| `apps` | `kubectl -n argocd delete applicationset apps` |
| `alb` | EC2 → 로드 밸런서에서 app-bird-3 ALB 0개가 될 때까지 대기(1~2분) |
| `karpenter` | `kubectl delete nodeclaims --all` → EC2에서 태그 `karpenter.sh/discovery=app-bird-3` 인스턴스 0개까지 대기. **스택보다 먼저**(lab-D011) |
| `logs` | `kubectl -n argocd scale statefulset argocd-application-controller --replicas=0` → `kubectl -n monitoring scale statefulset loki --replicas=0` → `loki-0`이 사라질 때까지(최대 3분). **스택보다 먼저**: 스택이 Loki 권한을 먼저 지우면 남은 로그가 S3에 못 올라간다(12-09 실험 13) |
| `dns` | Route 53에서 `origin-<앱>` 레코드가 사라졌는지 확인 |
| `cluster` | 콘솔: 노드그룹 삭제 → 클러스터 삭제(스택으로 만들었으면 스택 삭제) |
| `check` | `bash ops/check/check-keep.sh post` |

## 항상 손 (자동화하지 않음)
- 비밀 값: 앱별 CloudFront 비밀 헤더(아래), `/app-bird-3/<앱>/admin`(`admin-set.py --save-ssm`), 배포 키(runbook 4-5 B).

### 관리자 비밀번호 정하기·SSM 보관 (aws.admin 앱, 처음 한 번·바꿀 때)
스크립트는 app-bird-2 것을 앱 설정 파일과 함께 쓴다(저장소 맨 위에서, `lab` CloudShell, 처음 한 번 `python3 -m pip install argon2-cffi`):
```
python3 services/app-bird-2/scripts/admin-set.py --settings services/app-bird-3/cluster/apps/lab/base/settings.lab.json --save-ssm /app-bird-3/lab/admin
```
아이디(Enter = 기본)·비밀번호 2번(화면에 안 보임) → 테이블 관리자 덮어씀 + **로그인 잠금·세션 전부 지움** → SSM에 아이디·해시 보관(비밀번호는 저장 안 함). 확인: `bash services/app-bird-3/ops/check/check-manual.sh | grep 관리자`. 다른 앱은 `cluster/apps/<앱>/base/settings.<앱>.json`, `/app-bird-3/<앱>/admin`. 2026-12-10 lab 실행.

### 새 앱 비밀 헤더 만들기 (화면 있는 앱, 한 번)
**자동(2026-12-10, lab-Q44 ①)**: `up.sh` check 단계가 없으면 같은 방식으로 만들고 있으면 둔다. 아래는 손으로 할 때.
앱마다 값이 달라야 한다(앱끼리 원본 분리). 위치는 `python3 services/app-bird-3/ops/config.py secrets`로 확인(기본 `/app-bird-3/<앱>/origin-verify`, lab만 `/app-bird-3/origin-verify`).
```bash
aws ssm put-parameter --name /app-bird-3/<앱>/origin-verify --type SecureString --value "$(openssl rand -hex 24)"
```
값은 화면에 내지 않는다. 그 뒤 `up.sh --only app`(CloudFront에 넣음) → `--only argocd`(ALB 규칙에 넣음).
- 비용 확인, main 병합, 처음 한 번 Q07.

## 이 폴더 파일
| 파일 | 용도 |
|---|---|
| `iam/` | 사람이 콘솔에서 적용하는 권한(사용자 `lab`, CI 역할, 파드 정책). 스택이 쓰는 권한은 `aws/iam/` |
| `ecr-lifecycle-policy.json` | ECR 최근 30개 유지(lab-Q12, 이제 `app-data.yaml`에 포함) |
| `tmp/` | **일회용·임시 스크립트**(평소 절차엔 안 씀, 필요할 때 다시 씀) |
| `tmp/tmp-apply.sh` | ArgoCD 없이 `kubectl apply -k`로 앱 배포(4단계 실측용, 문제 분리용) |
| `tmp/tmp-add-api-behaviors.sh` | CloudFront `/api/*` 동작 추가(손 시절, 이제 `aws/cfn/app.yaml`에 포함) |
| `tmp/tmp-q07-*` | 손 자원 → 스택 이전(아래 Q07 기록) |

### ECR 손으로 만들기
콘솔: ECR → 저장소 생성 → 이름 `app-bird-3/<앱>`, 태그 변경 불가(Immutable), 태그 `Service=app-bird-3`·`Env=lab`·`App=<앱>` → 아래 수명 주기 적용.

### ECR 손으로 지우기 (앱을 없앨 때만, 되돌릴 수 없음)
자동(`down.sh`)은 ECR을 **지우지 않는다**(Retain, 이미지 보존). 앱 자체를 없앨 때만:
1. 쓰는 곳이 없는지 확인: `cluster/apps/<앱>/` 폴더가 없어야 한다(`remove-app.sh`).
2. 이미지 수 확인: `aws ecr describe-images --repository-name app-bird-3/<앱> --query 'length(imageDetails)'`
3. 콘솔: ECR → 저장소 선택 → 삭제(이미지 포함). 스택으로 만들었으면 `app-bird-3-app-<앱>-data` 스택을 지워도 Retain이라 남으므로 이 단계가 필요하다.

### ECR 수명 주기 손으로 적용
콘솔: ECR → 저장소 → 수명 주기 정책 → 규칙: 이미지 상태 모두, 이미지 수 > 30, 만료. 또는:
```bash
aws ecr put-lifecycle-policy --region ap-northeast-2 --repository-name app-bird-3/lab \
  --lifecycle-policy-text file://services/app-bird-3/manual/ecr-lifecycle-policy.json
```

## 처음 한 번: 손 자원 → 스택 (lab-Q07 A안, 2026-12-05)
base는 지우고 새로 만들고(무료), 나머지는 가져온다(import). ACM 인증서·Route 53 레코드는 가져오기 미지원 → 스택이 새로 만든다.
| 순서 | 명령(저장소 맨 위) | 하는 일 |
|---|---|---|
| 0 | (루트) `lab-operators-policy`를 `manual/iam/lab-operators-policy.json`으로 갱신 | 스택 `app-bird-3-*` 변경 허용 |
| 1 | `bash services/app-bird-3/manual/tmp/tmp-q07-delete-manual-base.sh [--apply]` | 손 base 삭제 |
| 2 | `bash services/app-bird-3/ops/up.sh --only base` | base 스택 생성 |
| 3 | `python3 services/app-bird-3/manual/tmp/tmp-q07-import.py data lab [--apply]` → `up.sh --only data` | 테이블·ECR 가져오기 → 템플릿 값 맞춤 |
| 4 | `up.sh --only edge` | us-east-1 새 인증서(자동 DNS 검증) |
| 5 | `python3 services/app-bird-3/manual/tmp/tmp-q07-import.py app lab [--apply]` | 역할·S3·CloudFront 가져오기 |
| 6 | `bash services/app-bird-3/manual/tmp/tmp-q07-delete-records.sh lab --apply` → 바로 `up.sh --only app` | lab 레코드 다시 만들기, 새 인증서로 교체(도메인 5~15분 끊김) |
| 7 | `curl -s -o /dev/null -w '%{http_code}\n' https://lab.nc2030.com/` → `check-keep.sh pre` | 확인 |
| 8 | 손으로 만든 옛 인증서 2개 삭제(사용 중 아님 확인 뒤) | 정리 |
2026-12-05 완료(옛 인증서 2개 삭제까지). `tmp-q07-*` 스크립트는 다른 앱을 옮길 때 다시 쓸 수 있어 임시로 남겨 둔다.

| 스크립트 | 무엇에 썼나 | 사용법 |
|---|---|---|
| `tmp-q07-delete-manual-base.sh` | 손으로 만든 base 자원(VPC 등 무료 자원)을 지워, base 스택이 새로 만들 수 있게 함 | 인자 없이 실행하면 지울 목록만 보여 줌, `--apply`면 yes 확인 뒤 삭제 |
| `tmp-q07-import.py` | 손으로 만든 자원을 지우지 않고 스택으로 가져옴(import). `data`: DynamoDB 테이블·ECR, `app`: 파드 역할·S3·OAC·캐시/요청 정책·CloudFront 함수·배포. 출력의 계정 번호는 `<ACCOUNT_ID>`로 가림 | `data\|app <앱이름>`은 미리보기, `--apply`면 실행 |
| `tmp-q07-delete-records.sh` | 손으로 만든 Route 53 A/AAAA 레코드를 지움(레코드는 가져오기가 안 돼 스택이 새로 만들어야 함). 지우면 바로 `up.sh --only app` 실행 | `<앱이름>`은 미리보기, `--apply`면 삭제 |
