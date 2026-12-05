# app-bird-3 (lab 컨테이너 플랫폼)

앱 코드는 app-bird-2를 그대로 쓴다. 이 폴더에는 그 앱을 lab에 맞게 **만들고(build)**, **AWS 자원을 정의하고(aws)**, **클러스터에 올리고(cluster)**, **켜고 끄는(ops 자동 / manual 손)** 파일만 있다. 문서는 `docs/services/app-bird-3/`.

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
