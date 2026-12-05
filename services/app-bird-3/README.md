# app-bird-3 (lab 컨테이너 플랫폼)

앱 코드는 app-bird-2를 그대로 쓴다. 이 폴더에는 그 앱을 lab에 맞게 **만들고(build)**, **AWS 자원을 정의하고(aws)**, **클러스터에 올리고(cluster)**, **켜고 끄는(ops 자동 / manual 손)** 파일만 있다. 문서는 `docs/services/app-bird-3/`.

## 무엇을 하려면 어디로
**자동** = 스크립트가 한다(`ops/`, `cluster/tools/`, CI). **손** = 사람이 콘솔·명령으로 한다(`manual/`, 절차는 `docs/.../infra/runbook.md`). 같은 일을 둘 다로 할 수 있으면 둘 다 적었다.

| 하고 싶은 일 | 자동 | 손 |
|---|---|---|
| 클러스터 켜기 | `bash ops/up.sh` (`--pause` 단계마다 멈춤) | `manual/README.md` "켜기" 표(단계별 대응) |
| 클러스터 끄기 | `bash ops/down.sh` | `manual/README.md` "끄기" 표 |
| 켜기 전·끈 뒤 점검 | `bash ops/check/check-keep.sh pre\|post` (`up`·`down`이 자동으로 부름) | — |
| 값 보기·바꾸기 | 보기: `python3 ops/config.py show` | 고치기: `settings.yaml`(공통), `cluster/apps/<앱>/app.yaml`(앱별) |
| 앱 추가·삭제 | `bash cluster/tools/add-app.sh` · `remove-app.sh` → `up.sh --only data,edge,app` | 새 앱 비밀 헤더 만들기(`manual/README.md`) |
| 앱 새 버전 배포 | main에 코드 병합 → 이미지 CI → 태그 커밋 → ArgoCD | ArgoCD 없이: `manual/tmp/tmp-apply.sh` |
| 화면 배포 | main 병합 → 화면 CI → S3 | — |
| 사람·CI 권한 | — | `manual/iam/` (루트가 콘솔에서 적용) |
| 파드·컨트롤러 권한 | `aws/iam/` 원본 → 템플릿에 들어감(`up.sh`) | — |
| 비밀 값(비밀 헤더, 관리자, 배포 키) | — | `manual/README.md` "항상 손", 배포 키는 runbook 4-5 B |
| 문제가 생기면 | — | `docs/services/app-bird-3/infra/troubleshooting.md` |
| 일회용·임시 스크립트 | — | `manual/tmp/` |

## 폴더
| 폴더 | 뜻 | 누가 / 언제 |
|---|---|---|
| `build/config/` | lab 설정 덮어쓰기(`lab-overrides.yaml`, `apply_overrides.py`) | 화면 빌드, 파드 설정 생성 때 |
| `build/frontend/` | 화면 빌드(`build.sh`) | 화면 CI |
| `build/image/` | 서버 이미지(`Dockerfile`, arm64) | 이미지 CI |
| `aws/cfn/` | AWS 자원 템플릿(CloudFormation, 앱 공용). ECR·DynamoDB는 `app-data.yaml`, 자원별 위치표 `aws/README.md` | `ops/up.sh`가 배포 |
| `aws/iam/` | 템플릿 안 정책의 원본(같은지 CI가 검사) | 기록 |
| `settings.yaml` | **공통값**(리전·네트워크·클러스터·비밀 위치·앱 기본값). 앱별 값은 `cluster/apps/<앱>/app.yaml`의 `aws:`. 한눈에: `python3 ops/config.py show` | 사람이 고침, ops·CI가 읽음 |
| `ops/` | **자동화**: 켜기·끄기(`up.sh`·`down.sh`, 단계 선택), `check/`(점검·검사) | 사람·나중에 GitHub Actions |
| `manual/` | **손으로 할 때** 가이드와 임시 스크립트(단계별로 자동 대응 표시), `manual/iam/`(손으로 적용하는 사람·CI 권한) | 사람 |
| `cluster/apps/<앱>/` | 앱마다 폴더 하나(지금은 `lab`): `app.yaml`(이름·네임스페이스), `base/`(01~04, kustomization, 파드 설정), `ingress/` | ArgoCD ApplicationSet이 자동 등록·동기화 |
| `cluster/argocd/` | ArgoCD 설치, AppProject 2개, ApplicationSet 2개(`install.sh`) | 클러스터 생성일 한 번 |
| `cluster/platform/<부품>/` | 공용 부품(LB Controller, external-dns 등, 5단계부터) | ArgoCD ApplicationSet |
| `cluster/tools/` | 사람용: `add-app.sh`·`remove-app.sh`(앱 추가·삭제, lab-D024), `make-settings.sh`(앱 lab 파드 설정 생성/검사) | 사람 |
| `cluster/tools/ci/` | CI용: `set-tag.py`(이미지 CI가 태그 커밋), `check-manifests.py`(매니페스트 검사) | GitHub Actions |

CI/CD는 GitHub 규칙상 `.github/workflows/`에 있다.

| 워크플로 | 쓰는 폴더 | 결과 |
|---|---|---|
| `app-bird-3-frontend.yml` | `build/frontend`, `build/config` | S3 → lab.nc2030.com |
| `app-bird-3-image.yml` | `build/image`, `cluster/tools/ci/set-tag.py` | ECR push → `cluster/apps/lab/base` 태그 커밋 → ArgoCD 반영 |
