# 앱 `lab` 매니페스트 (네임스페이스 app-bird-3)

<!-- 구성: 자동 생성(ops/config.py gen), 손으로 고치지 않음 -->
## 구성 (`app.yaml` + `settings.yaml` 기본값)

| 부분 | 있음 | 자원 | 만드는 곳 |
|---|---|---|---|
| 이미지 | ✅ | ECR `app-bird-3/lab`, 최근 30개 유지 (공통 기본값) | `aws/cfn/app-data.yaml` |
| 데이터 | ✅ | DynamoDB `app-bird-3-data` | `aws/cfn/app-data.yaml` |
| AWS 권한 | ✅ | 역할 `app-bird-3-lab` ↔ `app-bird-3/api` | `aws/cfn/app.yaml` + `cluster.yaml` |
| 관리자 자동 등록 | ✅ | SSM `/app-bird-3/lab/admin` | `ops/up.sh` admin |
| 화면·CDN | ✅ | `lab.nc2030.com`(영역 `<HOSTED_ZONE_ID>` (공통 기본값)) → CloudFront → S3 `<FRONTEND_BUCKET>` | `aws/cfn/app.yaml`, `app-edge.yaml` |
| API 공개 | ✅ | `lab.nc2030.com/api` → CloudFront → `origin-lab.nc2030.com`(공유 ALB) → Service api | `ingress/`(LB Controller·external-dns) |
| 들어오는 연결 | ✅ | 같은 앱, 공유 ALB만(나머지 차단) | `base/05-networkpolicy.yaml`(자동 생성), `app.yaml` allowFrom |

클러스터 안(네임스페이스 `app-bird-3`, ArgoCD가 Git에서 올림): `app.yaml`, `base/01-namespace.yaml`, `base/02-serviceaccount.yaml`, `base/03-deployment.yaml`, `base/04-service.yaml`, `base/05-networkpolicy.yaml`, `base/06-scaledobject.yaml`, `base/07-podmonitor.yaml`, `base/envoy.yaml`, `base/kustomization.yaml`, `base/settings.lab.json`, `ingress/06-ingress.yaml`, `kustomization.yaml`
<!-- 구성 끝 -->


## 파일

| 경로 | 단계 | 내용 |
|---|---|---|
| `base/01-namespace.yaml` | 4 | M1 네임스페이스 `app-bird-3` |
| `base/02-serviceaccount.yaml` | 4 | M2 서비스 계정 `api`(Pod Identity로 AWS 권한 연결) |
| `base/03-deployment.yaml` | 4 | M3 Deployment `api`(파드 정의) |
| `base/04-service.yaml` | 4 | M4 Service `api`(파드 앞 고정 주소) |
| `base/kustomization.yaml` + `settings.lab.json` | 4 | M5 ConfigMap `api-settings`(lab 설정) 생성과 묶음 |
| `ingress/06-ingress.yaml` | 5 | M6 Ingress `api`: ALB 초안(LB Controller, external-dns 설치 뒤) |
| `../../tools/make-settings.sh` | - | `base/settings.lab.json` 생성(`--check`: 최신인지 확인) |
| `../../../manual/tmp/tmp-apply.sh` | 4 | (손) 레지스트리 주소·태그를 넣어 `kubectl apply -k`, 롤아웃 확인 |

- 이미지 안 설정은 상용 값(상용 테이블 이름 등)이다. 파드는 lab 설정을 ConfigMap으로 받는다(`SETTINGS_PATH=/config/settings.json`). 비밀값은 없다.
- 이중 안전장치: 파드 역할(Pod Identity `app-bird-3-lab`)은 테이블 `app-bird-3-data`만 허용한다. 설정이 잘못돼도 상용 테이블에 쓸 수 없다.
- 계정 ID는 저장소에 적지 않는다. `tmp-apply.sh`가 실행할 때 계산한다.
