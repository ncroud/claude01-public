# PRD: app-bird-3 (앱을 담는 EKS 실습 플랫폼)

> **상태: 제안** | 위치: `docs/services/app-bird-3/` | 영역별 세부는 `infra/infrastructure.md`. 확정되지 않은 것은 7장에만 둔다.
> 장 번호(1~7)를 바꾸지 않는다.

## 1. 개요
| 항목 | 내용 |
|---|---|
| 서비스 | 앱을 컨테이너 이미지로 담아 EKS에서 돌리는 플랫폼. 첫 앱은 app-bird-2(수학 도구) |
| 주소 | `lab.nc2030.com` |
| 사용자 | 운영자 본인(설치 흐름 학습), 테스트 방문자 |
| 계정 | 관리 계정, 서울(CloudFront 인증서는 us-east-1) |

## 2. 목표와 비목표
**목표**
- G1. CloudFormation · ECR · EKS · ArgoCD · 관측 · Karpenter를 **한 단계씩 수동 설치 → 템플릿화**하며 익힌다.
- G2. 클러스터를 **지우고 다시 만들어도 같은 서비스가 그대로 동작**한다.
- G3. **앱 교체**가 앱 선언 파일과 이미지만 바꾸는 일로 끝난다.
- G4. 꺼져 있을 때 월 $1 미만, 켜져 있을 때 시간당 약 $0.25 안팎.
- G5. GPU, STT·TTS, Redis, RDS를 나중에 붙일 자리를 막지 않는다.

**비목표**
- 상용 `calc.nc2030.com`(Lambda)을 바꾸는 일. 상용 카나리 전환은 이후 단계.
- 24시간 운영, 멀티 리전, NAT Gateway.
- 지금 단계의 RDS·GPU·Redis 구축.

## 3. 기능 요구사항 (목록)
| ID | 메뉴·기능 | 대상 | 화면 | 서버 |
|---|---|---|---|---|
| F1 | app-bird-2 화면 제공 | 방문자 | S3 + CloudFront | – |
| F2 | app-bird-2 API(`/api/*`) | 방문자 | – | api 파드(EKS) → DynamoDB(lab) |
| F3 | 관리자 화면 | 운영자 | 같은 화면 | 같은 API, Origin 검사 기준은 lab 주소 |
| F4 | 앱 교체 | 운영자 | 앱 선언 파일 수정 | ArgoCD가 Git대로 반영 |
| F5 | 클러스터 생성·삭제 | 운영자 | – | 멱등 스크립트 + CloudFormation |
| F6 | 관측 | 운영자 | Grafana | Prometheus, Loki(S3), CloudWatch 데이터 소스 |

## 4. 비기능 요구사항
| 구분 | 요구사항 |
|---|---|
| 성능 | 테스트 수준. 앱 성능 기준은 `services/app-bird-2/prd.md` 4장 |
| 보안 | ALB는 CloudFront 접두사 목록만 허용 + 비밀 헤더 검사. 파드 권한은 Pod Identity로 파드별 최소 권한. 장기 접근 키 없음(CI는 OIDC) |
| 가용성 | 필요할 때만 켬. 꺼져 있을 때 화면은 뜨고 `/api`는 안내 응답 |
| 복구 | 다시 만드는 스택 삭제 → 재생성 → 스크립트 1회 → ArgoCD 동기화로 같은 상태. 데이터는 남겨 두는 스택에 있음 |
| 멱등성 | 모든 스택 배포·스크립트는 여러 번 실행해도 결과가 같다 |
| 비용 | 1장 G4. 단계마다 비용을 `infra/infrastructure.md` 7장에 기록 |

## 5. 설정값
앱 교체 때 바꾸는 값은 앱 선언 파일(`services/app-bird-3/cluster/apps/<앱>/app.yaml`)과 ConfigMap으로 주입한다. 이미지에는 넣지 않는다.

| 키 | 값 |
|---|---|
| `service.origin` | `https://lab.nc2030.com` (app-bird-2 설정 덮어쓰기. 틀리면 관리자 로그인 403) |
| `service.tableName` | lab 전용 DynamoDB 테이블 이름 |
| `app.image` | ECR 이미지 주소:커밋 SHA |
| `app.port` | 8080 (app-bird-2 api의 기본 PORT) |
| `app.health` | 헬스체크 경로 |
| `app.needs` | 앱 요구 선언: dynamodb, gpu, redis(none/cache/managed), rds(none/aurora-serverless), aws(예: transcribe, polly) |

## 6. 검증 기준 (단계 완료 조건)
- V1. 단계마다 수동 설치 결과와 CloudFormation 재생성 결과의 동작이 같다.
- V2. 삭제 후 남은 과금 자원이 없다(EC2, ALB, ENI, EIP 확인).
- V3. `lab.nc2030.com` 화면·계산·관리자 로그인이 동작한다.
- V4. 같은 스택 배포를 두 번 실행하면 두 번째는 변경 없음으로 끝난다.
- V5. 이미지 태그만 바꾼 커밋이 ArgoCD로 반영된다(앱 교체 리허설).
- V6. Grafana에서 CloudFront·ALB·파드 세 층의 요청 수를 함께 본다.

## 7. 보류·미결정
| 항목 | 상태 | 영향 |
|---|---|---|
| 앱 지표 엔드포인트 | lab-Q01 | 7단계 관측 범위 |
| IAM 권한 | 확정(lab-D013) | – |
| 확장 스택(GPU, Redis, RDS, STT·TTS) | 자리만 둠(lab-D012) | 해당 앱이 들어올 때 |
