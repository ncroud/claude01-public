# app-bird-3 미결정 사항

> 상태: **운영 문서** | 위치: `docs/services/app-bird-3/` | 결정되면 `decisions.md`로 옮긴다. 상태 라벨 뜻은 `common/decision-ledger.md` 0장.

## A. 질문
| ID | 상태 | 질문 | 현재 안 | 관련 결정 | 근거 문서 |
|---|---|---|---|---|---|
| lab-Q01 | 미결정 | 앱 지표(Prometheus `/metrics`)를 app-bird-2에 추가하나 | 7단계 전에 결정. 처음엔 로그 기반 집계 | lab-D009 | `infra/infrastructure.md` 6장 |
| lab-Q02 | 부분확정 | app-bird-2 코드 변경 시 lab 이미지도 같은 커밋에서 빌드하나 | 사용자 2026-12-03: ECR은 CI용, **자동/수동을 고를 수 있게**(저장소 변수 `LAB_IMAGE_AUTO`, 기본 수동). 매니페스트 태그 자동 갱신은 `main` 브랜치 보호 확인 후 | lab-D005 | `infra/infrastructure.md` 5장 |
| lab-Q08 | 미결정 | `app-bird-3-*` 역할에 권한 경계를 강제하나 | 지금은 넓은 관리형 정책 붙이기만 거부. 사람이 늘면 경계 추가 | lab-Q03 | `infra/infrastructure.md` 8-2 |
| lab-Q03 | 확정 | 사람 작업용 권한을 어떻게 두나 | **lab-D013으로 확정**(2026-12-03): 사용자 `lab`, 그룹 `lab-operators`, 정책 `lab-operators-policy`. 허용·거부 12개 확인 | lab-D013 | `infra/infrastructure.md` 8장 |
| lab-Q09 | 미결정 | 작업 넘기기 스위치(app-bird-2 코드 변경)를 언제 `main`에 병합하나 | 병합하면 상용 백엔드 CI가 Lambda를 다시 배포한다(기본값이 같아 동작은 그대로). 이미지 워크플로가 `main`에서만 실행되므로 CI 첫 실행 전에 병합해야 한다. 시점은 사용자가 정한다 | lab-D001 | `infra/infrastructure.md` 4장 |
| lab-Q10 | 미결정 | lab 화면 빌드에 lab 주소를 어떻게 넣고, 검색엔진 색인을 어떻게 막나 | 화면 빌드가 주소 설정으로 canonical·sitemap·robots.txt를 만든다. lab 빌드는 주소를 `https://lab.nc2030.com`으로 바꾸고 robots.txt `Disallow: /` + noindex. 설정 덮어쓰기 방식은 2단계에서 정함 | lab-D005 | `infra/runbook.md` 4장 |
| lab-Q04 | 미결정 | 관리형 노드그룹 크기 | t4g.medium 2대(arm64) | lab-D002 | `infra/infrastructure.md` 7장 |
| lab-Q05 | 이월 | 인프라 스택 배포를 CI로 옮기나 | 수동 설치와 템플릿화를 익힌 뒤 결정 | lab-D006 | `infra/infrastructure.md` 5장 |
| lab-Q06 | 미결정 | 클러스터가 꺼졌을 때 `/api` 오류를 어떻게 보여 주나 | CloudFront 사용자 정의 오류 응답(S3 안내 파일) | lab-D004 | `infra/infrastructure.md` 2장 |
| lab-Q07 | 확인대기 | 남겨 둔(Retain) 자원을 다시 스택에 넣는 방식 | `--import-existing-resources` 지원 범위 확인, 안 되면 IaC 생성기 | lab-D010 | `infra/runbook.md` 3장 |

## B. 확인할 사실
- [ ] 서울 리전 단가(EKS, t4g, ALB, 공인 IPv4, CloudFront 한국 전송)
- [ ] EKS 관리형 ArgoCD(EKS Capabilities)의 요금과 CloudFormation 지원 범위
- [ ] GPU 인스턴스 할당량(신규 계정 기본 0 여부)
- [ ] ElastiCache Serverless 최소 과금
