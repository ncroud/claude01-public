# calc 앱 매니페스트 (app-bird-3 lab, 네임스페이스 lab-calc)

| 경로 | 단계 | 내용 |
|---|---|---|
| `base/01-namespace.yaml` | 4 | M1 네임스페이스 `lab-calc` |
| `base/02-serviceaccount.yaml` | 4 | M2 서비스 계정 `api`(Pod Identity로 AWS 권한 연결) |
| `base/03-deployment.yaml` | 4 | M3 Deployment `api`(파드 정의) |
| `base/04-service.yaml` | 4 | M4 Service `api`(파드 앞 고정 주소) |
| `base/kustomization.yaml` + `settings.lab.json` | 4 | M5 ConfigMap `api-settings`(lab 설정) 생성과 묶음 |
| `ingress/06-ingress.yaml` | 5 | M6 Ingress `api`: ALB 초안(LB Controller, external-dns 설치 뒤) |
| `make-settings.sh` | - | `base/settings.lab.json` 생성(`--check`: 최신인지 확인) |
| `tmp-apply.sh` | 4 | 레지스트리 주소·태그를 넣어 `kubectl apply -k`, 롤아웃 확인 |

- 이미지 안 설정은 상용 값(상용 테이블 이름 등)이다. 파드는 lab 설정을 ConfigMap으로 받는다(`SETTINGS_PATH=/config/settings.json`). 비밀값은 없다.
- 이중 안전장치: 파드 역할(Pod Identity `app-bird-3-calc`)은 테이블 `app-bird-3-data`만 허용한다. 설정이 잘못돼도 상용 테이블에 쓸 수 없다.
- 계정 ID는 저장소에 적지 않는다. `tmp-apply.sh`가 실행할 때 계산한다.
