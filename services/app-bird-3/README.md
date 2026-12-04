# app-bird-3 (lab 컨테이너 플랫폼)

앱 코드는 app-bird-2를 그대로 쓴다. 이 폴더에는 그 앱을 lab에 맞게 **만들고(build)**, **AWS에 기록·적용하고(aws)**, **클러스터에 올리는(cluster)** 파일만 있다. 문서는 `docs/services/app-bird-3/`.

| 폴더 | 뜻 | 누가 / 언제 |
|---|---|---|
| `build/config/` | lab 설정 덮어쓰기(`lab-overrides.yaml`, `apply_overrides.py`) | 화면 빌드, 파드 설정 생성 때 |
| `build/frontend/` | 화면 빌드(`build.sh`) | 화면 CI |
| `build/image/` | 서버 이미지(`Dockerfile`, arm64) | 이미지 CI |
| `aws/iam/`, `aws/ecr/`, `aws/cloudfront/` | AWS 리소스 정책·설정 기록 | 사람이 콘솔/CLI로 적용 |
| `cluster/apps/<앱>/` | 앱마다 폴더 하나(지금은 `lab`): `app.yaml`(이름·네임스페이스), `base/`(01~04, kustomization, 파드 설정), `ingress/` | ArgoCD ApplicationSet이 자동 등록·동기화 |
| `cluster/argocd/` | ArgoCD 설치, AppProject 2개, ApplicationSet 2개(`install.sh`) | 클러스터 생성일 한 번 |
| `cluster/platform/<부품>/` | 공용 부품(LB Controller, external-dns 등, 5단계부터) | ArgoCD ApplicationSet |
| `cluster/tools/` | `add-app.sh`·`remove-app.sh`(앱 추가·삭제 순서와 확인, lab-D024), `set-tag.py <앱> <태그>`(CI 태그 갱신), `check-manifests.py`(검사), `make-settings.sh`(앱 lab의 파드 설정 생성/검사), `tmp-apply.sh <앱>`(임시 수동 배포) | CI·사람 |

CI/CD는 GitHub 규칙상 `.github/workflows/`에 있다.

| 워크플로 | 쓰는 폴더 | 결과 |
|---|---|---|
| `app-bird-3-frontend.yml` | `build/frontend`, `build/config` | S3 → lab.nc2030.com |
| `app-bird-3-image.yml` | `build/image`, `cluster/tools/set-tag.py` | ECR push → `cluster/apps/lab/base` 태그 커밋 → ArgoCD 반영 |
