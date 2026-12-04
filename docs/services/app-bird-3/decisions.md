# app-bird-3 결정 기록

> 상태: **제안(사용자 대화로 정함, 2026-12-03)** | 위치: `docs/services/app-bird-3/` | 번호는 `lab-D001`부터. 변경은 사용자 허락 후.

## 확정 항목
| ID | 결정 | 날짜 |
|---|---|---|
| lab-D001 | app-bird-3은 **앱을 담는 플랫폼**이다. 앱은 app-bird-2의 것을 이미지로 가져다 쓰고, 다른 앱으로 **바꿔 끼우기 쉽게** 만든다 | 2026-12-03 |
| lab-D002 | 클러스터는 **EKS**, 테스트할 때만 만들고 끝나면 지운다 | 2026-12-03 |
| lab-D003 | 주소는 `lab.nc2030.com`(서브도메인 규칙 `<서비스>-lab`의 예외: 앱이 바뀌어도 주소 유지) | 2026-12-03 |
| lab-D004 | 진입점은 **CloudFront 하나**. 기본 경로는 S3(프런트), `/api/*`는 원본 `origin-lab.nc2030.com` → ALB | 2026-12-03 |
| lab-D005 | 프런트는 **S3 업로드**, 백엔드는 **ECR push** | 2026-12-03 |
| lab-D006 | IaC는 **CloudFormation**, 템플릿은 Git(`services/app-bird-3/aws/`)에 둔다. 수동 설치 후 템플릿화한다 | 2026-12-03 |
| lab-D007 | DB는 **DynamoDB 유지**(lab 전용 테이블). 대용량 로그는 **S3에 축적**(Athena·Loki로 조회). RDS는 필요할 때 별도 단계 | 2026-12-03 |
| lab-D008 | 스택은 **남겨 두는 스택**(VPC, ECR, S3, DynamoDB, CloudFront 등)과 **다시 만드는 스택**(EKS, 노드, 클러스터 IAM)으로 나눈다. 데이터 자원은 `DeletionPolicy: Retain` | 2026-12-03 |
| lab-D009 | 클러스터 안은 **ArgoCD가 Git 기준으로 관리**한다. 스크립트로 직접 설치하는 것은 ArgoCD까지만. 관측 도구·LB Controller·Karpenter는 ArgoCD 이후 | 2026-12-03 |
| lab-D010 | 모든 스크립트·스택 배포는 **멱등**(없으면 만들고, 같으면 넘어가고, 다르면 고침) | 2026-12-03 |
| lab-D011 | 삭제는 **클러스터 안 자원 정리(Karpenter 노드, ALB) → 확인 → 스택 삭제** 순서 | 2026-12-03 |
| lab-D012 | 확장(GPU, STT·TTS, Redis, RDS, Karpenter)은 **자리만 열어 두고** 필요할 때 단계로 추가한다. 앱 요구는 앱 선언 파일 `needs`로 적는다 | 2026-12-03 |
| lab-D013 | 사람 작업용 권한은 **별도 사용자 `lab`, 그룹 `lab-operators`, 정책 `lab-operators-policy`**(`services/app-bird-3/aws/iam/lab-operators-policy.json`). 루트가 적용, 허용·거부 12개 항목 확인(`infra/runbook.md` 0-1장) | 2026-12-03 |
| lab-D014 | **파드용 코드는 `services/app-bird-2/pod/`에 따로** 둔다. 상용 Lambda용 `backend/`는 바꾸지 않고, 별도 Cargo 작업공간에서 그 라이브러리를 그대로 쓴다. 동시 실행 제한·정상 종료·멈춘 작업 정리·`/api/health`는 여기에만 있다. 이미지 빌드 전용 | 2026-12-03 |
| lab-D015 | **비동기 작업은 SQS 공유 대기열**(일반 큐 + DLQ, `lab-base`). 모든 파드가 한 대기열을 나눠 쓰고 죽으면 다른 파드가 이어받는다. 중복은 조건부 상태 변경으로 멱등 처리. Kafka·DynamoDB 대기열은 비교 후 제외(`infra/infrastructure.md` 4-1장) | 2026-12-03 |
| lab-D016 | **ArgoCD 설치(6단계) 뒤에는 ECR에 새 이미지가 올라가면 자동으로 배포**한다(사용자 2026-12-04). 방식은 A: 이미지 CI가 ECR push 뒤 매니페스트 태그를 Git에 커밋 → ArgoCD 자동 동기화(lab-Q27). 구현은 6단계. 4단계 `tmp-apply.sh` 수동 적용은 ArgoCD 전 임시 단계 | 2026-12-04 |
| lab-D017 | **ArgoCD 화면은 외부에 공개하지 않고 port-forward로 본다**(사용자 2026-12-04): 사용자 PC에서 `kubectl -n argocd port-forward svc/argocd-server 8080:80` → `http://localhost:8080`. CloudShell에서는 브라우저로 열 수 없어 상태는 명령으로 본다. `lab.nc2030.com/argocd`는 공개 앱과 같은 출처라 쓰지 않는다. 클러스터 완성 후에는 서브도메인으로 연다(lab-Q28, 세부는 그때) | 2026-12-04 |
| lab-D018 | **매니페스트 검사 CI는 배포와 따로 돌고, 작업 브랜치에서 먼저 돌려 통과할 때만 main 병합을 제안한다(방식 B). 작업 브랜치에서만 돈다**(사용자 2026-12-04). main 보호 규칙·PR 필수(방식 C)는 쓰지 않는다. 저장소 변수 `LAB_MANIFESTS_AUTO=false`로 끈다 | 2026-12-04 |
| lab-D019 | **ArgoCD 저장소 읽기는 읽기 전용 배포 키로 한다. 이를 위해 GitHub 조직 `ncroud`의 배포 키 금지 정책을 풀었다**(사용자 2026-12-04). 대안이던 GitHub App(권장, 만료 없음)·개인 토큰(만료 있음)은 쓰지 않는다. 조직 전체 저장소에서 배포 키를 추가할 수 있게 되므로, lab을 끝내면 키를 지우고 정책을 다시 끈다 | 2026-12-04 |

## 변경 이력
| 날짜 | 내용 |
|---|---|
| 2026-12-03 | 처음 작성. VPC는 처음에 다시 만드는 스택이었으나 RDS·ElastiCache 자리를 위해 남겨 두는 스택으로 옮김(`decision-ledger.md` 2장 #1) |
| 2026-12-03 | lab-Q03을 lab-D013으로 확정(정책 적용·확인 완료) |
| 2026-12-03 | lab-D014 추가(사용자: 파드용은 별도로, 기존 백엔드 코드 원복). lab-Q16·Q17·Q18·Q23 확정 |
| 2026-12-03 | lab-D015 추가(사용자: SQS로 정함) |
| 2026-12-04 | lab-D016 추가(사용자: ArgoCD 뒤 이미지 변경 시 자동 배포, 방식 A) |
| 2026-12-04 | lab-D017 추가(사용자: ArgoCD 화면은 port-forward) |
| 2026-12-04 | lab-D018 추가(사용자: 매니페스트 검사 CI 방식 B, 온오프 변수) |
| 2026-12-04 | lab-D019 추가(사용자: 조직 정책을 풀고 배포 키 사용) |
