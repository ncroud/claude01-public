# app-bird-3 (앱을 담는 EKS 실습 플랫폼)

> 상태: **운영(구축 중)** | 위치: `docs/services/app-bird-3/` | 2026-12-03 설계 → 1~6·9단계 완료, 7(관측)·8(Karpenter) 진행. 현재 단계는 `checklist.md`, 열린 질문은 `open-items.md`.

- 서비스 코드: `lab` (결정 `lab-D`, 질문 `lab-Q`)
- 계정: 관리 계정(app-bird-2와 같은 계정, 서울). 작업 전에 항상 확인(작업 원칙 13)
- 주소: `lab.nc2030.com` (원본용 내부 이름 `origin-lab.nc2030.com`)

## 한 줄 요약
앱을 새로 만들지 않는다. **app-bird-2의 앱을 이미지로 담아 EKS에서 돌리는 그릇**이고, 앱은 바꿔 끼울 수 있다. 목적은 IaC(CloudFormation)·ECR·EKS·ArgoCD·관측·Karpenter 설치 흐름을 하나씩 익히는 것이다.

## 세 원칙 (모든 단계에서 확인)
1. **비용**: 단계마다 켜져 있을 때(시간당)와 꺼져 있을 때(월) 비용을 따로 적는다.
2. **재현성**: 수동 설치 → 기록 → CloudFormation 템플릿화 → 삭제 → 재생성 → 같은 동작 확인. 데이터는 다시 만드는 스택에 두지 않는다.
3. **실습과 운영을 나눠 판단**(사용자 2026-12-09): 지금은 비용 때문에 자주 끄고 켜는 **실습** 단계다. 설계·결정·제안 때마다 "실습에서는 어떻고 상시 **운영**에서는 어떤가"를 함께 적고, 운영 쪽 일은 미리 만들지 않고 `infra/infrastructure.md` 11장에 모은다.

## 다음 할 일
- 8단계 Karpenter 마무리(6파드·4코어 상한, 실험 16), 다음 켜기 때 MARKER로 Loki 끄기 유실 대책 확인(lab-Q40), lab-D034(하루 계산 한도 10배) 적용 확인; 다음 켜기 시험에 lab-Q38(502 헤더)·lab-Q42 ①(관리 노드 강제 크래시) 포함. 순서는 `checklist.md`.

## 이 서비스에 적용되는 공통 결정
- D-001 서브도메인 분리, D-003 Lambda → 파드 전환 염두, D-007 Git 관리, D-012 도메인·인증서.
- 공통 로드맵(`common/ideas/implementation-roadmap.md`)의 4단계(k3s)를 건너뛰고 7-a단계(EKS 필요할 때만 생성)로 바로 간다(lab-D002).
- 서브도메인 규칙 `<서비스>-lab`의 예외로 `lab.nc2030.com`을 쓴다(lab-D003).

## 문서 목록
| 문서 | 영역 | 내용 |
|---|---|---|
| `decisions.md` | 전체 | 확정 결정(`lab-D001`~) |
| `open-items.md` | 전체 | 미결정 질문(`lab-Q01`~) |
| `decision-ledger.md` | 전체 | 번복 이력, 질문 출처 |
| `checklist.md` | 전체 | 설치 단계 작업표 |
| `prd.md` | 전체 | 목표, 요구사항, 설정값, 검증 |
| `infra/infrastructure.md` | 인프라 | 구성도, 스택 분리, CI/CD, 관측, 확장, 비용, 권한 |
| `infra/runbook.md` | 인프라 | 만들기·지우기 순서, 멱등 스크립트 규칙 |
| `infra/experiments.md` | 인프라 | 클러스터 실험 기록(날짜별, 수행한 명령·결과·판단) |
| `infra/troubleshooting.md` | 인프라 | 겪은 오류와 해결(번호별) |
- 앱 코드는 app-bird-2 것을 그대로 쓰므로 `fe/`, `be/` 문서는 두지 않는다. 앱 쪽 문서는 `services/app-bird-2/prd.md`를 본다.

## 문서 관계
| 문서 | 역할 | 상태 | 근거로 삼는 문서 | 이 문서를 근거로 하는 문서 | 관련 결정 |
|---|---|---|---|---|---|
| `prd.md` | 전체 요구사항 | 제안 | 사용자 요구(2026-12-03 대화) | `infra/infrastructure.md`, `infra/runbook.md` | lab-D001~lab-D012 |
| `infra/infrastructure.md` | 구성·비용·권한 | 운영 | `prd.md` | `infra/runbook.md`, `checklist.md` | lab-D004~lab-D012 |
| `infra/runbook.md` | 절차 | 운영 | `infra/infrastructure.md` | `checklist.md` | lab-D010, lab-D011 |
