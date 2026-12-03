# app-bird-3 k8s 매니페스트

| 경로 | 단계 | 내용 |
|---|---|---|
| `base/` | 4 | 네임스페이스 `app-bird-3`, 서비스 계정 `api`, Deployment `api`, Service `api`, ConfigMap `api-settings`(lab 설정) |
| `ingress/` | 5 | ALB Ingress 초안(LB Controller, external-dns 설치 뒤) |
| `make-settings.sh` | - | `base/settings.lab.json` 생성(`--check`: 최신인지 확인) |
| `apply.sh` | 4 | 레지스트리 주소·태그를 넣어 `kubectl apply -k`, 롤아웃 확인 |

- 이미지 안 설정은 상용 값(상용 테이블 이름 등)이다. 파드는 lab 설정을 ConfigMap으로 받는다(`SETTINGS_PATH=/config/settings.json`). 비밀값은 없다.
- 이중 안전장치: 파드 역할(Pod Identity `app-bird-3-api`)은 테이블 `app-bird-3-data`만 허용한다. 설정이 잘못돼도 상용 테이블에 쓸 수 없다.
- 계정 ID는 저장소에 적지 않는다. `apply.sh`가 실행할 때 계산한다.
