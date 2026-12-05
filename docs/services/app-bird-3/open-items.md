# app-bird-3 미결정 사항

> 상태: **운영 문서** | 위치: `docs/services/app-bird-3/` | 결정되면 `decisions.md`로 옮긴다. 상태 라벨 뜻은 `common/decision-ledger.md` 0장.

## A. 질문
> 앞으로 막힐 수 있는 곳(lab-Q11~lab-Q26)은 2026-12-03 사전 검토로 추가. 단계 순서는 `infra/runbook.md` 4장.
| ID | 상태 | 질문 | 현재 안 | 관련 결정 | 근거 문서 |
|---|---|---|---|---|---|
| lab-Q01 | 미결정 | 앱 지표(Prometheus `/metrics`)를 app-bird-2에 추가하나 | 7단계 전에 결정. 처음엔 로그 기반 집계 | lab-D009 | `infra/infrastructure.md` 6장 |
| lab-Q02 | 부분확정 | app-bird-2 코드 변경 시 lab 이미지도 같은 커밋에서 빌드하나 | 사용자 2026-12-03: ECR은 CI용, **자동/수동을 고를 수 있게**. 파드용 코드 분리(lab-D014) 뒤 사용자: **코드가 바뀌면 자동 빌드가 기본**(끄기 `LAB_IMAGE_AUTO=false`). 매니페스트 태그 자동 갱신은 `main` 브랜치 보호 확인 후 | lab-D005 | `infra/infrastructure.md` 5장 |
| lab-Q08 | 미결정 | `app-bird-3-*` 역할에 권한 경계를 강제하나 | 지금은 넓은 관리형 정책 붙이기만 거부. 사람이 늘면 경계 추가 | lab-Q03 | `infra/infrastructure.md` 8-2 |
| lab-Q03 | 확정 | 사람 작업용 권한을 어떻게 두나 | **lab-D013으로 확정**(2026-12-03): 사용자 `lab`, 그룹 `lab-operators`, 정책 `lab-operators-policy`. 허용·거부 12개 확인 | lab-D013 | `infra/infrastructure.md` 8장 |
| lab-Q09 | 미결정 | 이 브랜치를 언제 `main`에 병합하나 | 파드용 코드를 `services/app-bird-2/pod/`로 옮겨(lab-D014) 상용 `backend/`는 `main`과 같다. 병합해도 상용 배포 워크플로는 돌지 않는다. 이미지 워크플로가 `main`에서만 실행되므로 CI 첫 실행 전에 병합해야 한다. 시점은 사용자가 정한다 | lab-D001 | `infra/infrastructure.md` 4장 |
| lab-Q10 | 확정 | lab 설정 덮어쓰기: 화면(주소, 검색엔진 색인 차단)과 백엔드(주소, 테이블 이름)를 어떻게 바꾸나 | 사용자 2026-12-03: **app-bird-3에서 다른 값만 덮어쓰기(A 방식)**. `services/app-bird-3/build/config/lab-overrides.yaml` + `apply_overrides.py`, 화면은 `services/app-bird-3/build/frontend/build.sh`(robots 차단·noindex). app-bird-2 코드·설정 변경 없음 | lab-D001 | `infra/infrastructure.md` 4장 |
| lab-Q04 | 확정 | 관리형 노드그룹 크기 | 사용자 2026-12-03: **c7g.large 2대**(arm64, 계산형). 앱 파드 CPU 요청 1.5/상한 2·메모리 512Mi가 1대에 1개. t4g(버스트형)는 계산이 크레딧을 소진해 제외. 관측 단계에서 메모리 큰 노드 추가 검토 | lab-D002 | `infra/infrastructure.md` 7장 |
| lab-Q05 | 이월 | 인프라 스택 배포를 CI로 옮기나 | 수동 설치와 템플릿화를 익힌 뒤 결정 | lab-D006 | `infra/infrastructure.md` 5장 |
| lab-Q06 | 이월 | 클러스터가 꺼졌을 때 `/api` 오류를 어떻게 보여 주나 | CloudFront 사용자 정의 오류 응답(S3 안내 파일). 사용자 2026-12-04: 나중에 | lab-D004 | `infra/infrastructure.md` 2장 |
| lab-Q07 | 확정 | 남겨 둔(Retain) 자원을 다시 스택에 넣는 방식 | 사용자 2026-12-05 A안 실행 완료: base는 삭제 후 스택으로 새로 만듦, data·app은 가져오기(import), ACM 인증서·Route 53 레코드는 가져오기 미지원이라 스택이 새로 만듦(lab 도메인 약 10분 끊김). 확인: https 200, check-keep pre(배포 키 제외) 통과. 절차 `manual/README.md` 처음 한 번 | lab-D010 | `infra/runbook.md` 3장 |
| lab-Q11 | 확정 | `main` 브랜치 보호가 켜져 있나(CI가 매니페스트 태그를 `main`에 직접 커밋할 수 있나) | 켜져 있으면 CI가 태그 변경 PR을 만들거나 CI만 예외 허용. 꺼져 있으면 직접 커밋(`GITHUB_TOKEN` 커밋은 워크플로를 다시 실행하지 않음). 2026-12-04 확인: 이미지 CI 봇이 `main`에 직접 커밋(8a0c793) 성공 → 보호 꺼짐, 직접 커밋 방식 | lab-Q02 | `infra/infrastructure.md` 5장 |
| lab-Q12 | 확정 | ECR 수명 주기 규칙 | 사용자 2026-12-03: **최근 30개 유지**, 넘으면 오래된 것부터 만료. 정책 파일 `services/app-bird-3/manual/ecr-lifecycle-policy.json`, 지금은 콘솔로 적용하고 템플릿화 때 `lab-base`에 넣음 | lab-D010 | `infra/infrastructure.md` 2-1장 |
| lab-Q13 | 확정 | 이미지 CI 빌드 캐시 | 사용자 2026-12-03: **의존성 층 분리 + 캐시 저장**. Dockerfile plan/deps/build 단계, `actions/cache`에 BuildKit 로컬 캐시(키 = 의존성 파일 해시). 의존성이 바뀔 때만 다시 만든다. CI에서 캐시 적중 시간은 아직 확인 전(다음 실행) | lab-Q02 | `infra/infrastructure.md` 5장 |
| lab-Q14 | 확정 | lab CloudFront가 사용자 IP 헤더(`CloudFront-Viewer-Address`)를 원본에 넘기나 | 상용 calc와 같은 사용자 정의 원본 요청 정책을 `/api/*`에 적용. 빠뜨리면 모든 사용자가 같은 IP로 세져 한도에 걸림. 2026-12-04 확인: `app-bird-3-origin`에 `CloudFront-Viewer-Address` 포함 | lab-D004 | `services/app-bird-2/infra/infrastructure.md` 2장 |
| lab-Q15 | 미결정 | 사용자 `lab`이 상용 calc CloudFront를 실수로 바꾸지 않게 하나 | IAM으로 막지 못함(`infra/infrastructure.md` 8-2). 2단계에서 배포 ID·태그를 확인하는 절차를 런북에 넣고, 가능하면 태그 조건 거부를 시험 | lab-D013 | `infra/infrastructure.md` 8장 |
| lab-Q16 | 확정 | 파드·ALB 헬스체크 경로 | `pod/`에 `GET /api/health` 추가(DB 호출 없음, 종료 중 503). 상용에는 없음(lab-D014, 사용자 결정 2026-12-03) | lab-D001 | `infra/infrastructure.md` 4장 |
| lab-Q17 | 확정 | 파드 종료 때 처리 중 요청 보호 | `pod/`에서 SIGTERM 처리: 새 연결 닫기, 대기 작업 취소, 실행 중 계산은 최대 320초 기다림. 매니페스트 종료 유예 330초·preStop 10초(lab-D014, 사용자 결정 2026-12-03) | lab-D001 | `infra/infrastructure.md` 4장 |
| lab-Q18 | 확정 | 계산 중 파드가 죽으면 작업이 running에 멈추는 문제 | `pod/`에서 작업 조회 때 기준 시간을 넘은 queued·running을 실패(`interrupted`)로 바꾼다. **lab-D015(SQS)로 대체 예정**: 다른 파드가 이어받음(lab-Q26)(lab-D014, 사용자 결정 2026-12-03) | lab-D001 | `infra/infrastructure.md` 4장 |
| lab-Q19 | 부분확정 | 앱의 비용 보호(하루 상한, 1단계 일시 중지)가 파드에서 맞게 동작하나 | 자동 차단(`guard.stopStage`)은 lab에서 `off`(lab 덮어쓰기). 하루 계산 상한(`limits.dailyGbSeconds` 5000)은 그대로 둔다: 파드도 계산 시간 × 1GB로 세므로 하루 약 80분 계산에서 멈춘다. 실습에서 걸리면 그때 올린다. 4단계에서 확인 | lab-D001 | `services/app-bird-2/infra/infrastructure.md` 6장 |
| lab-Q20 | 확정 | lab DynamoDB 테이블과 첫 관리자 | 이름은 `app-bird-3-`로 시작(IAM), 키 `pk`·`sk`, TTL 속성 `expiresAt`, `lab-base`에 Retain. 첫 관리자는 `services/app-bird-2/scripts/admin-set.py`로 이 테이블에 등록. 사용자 2026-12-04: 테이블은 있음, 첫 관리자는 **클러스터 날 앱 확인 뒤** 등록, 해시를 SSM `/app-bird-3/lab/admin`에도 보관(lab-D030). 2026-12-04 테이블에 등록, 로그인 확인(Pod Identity → DynamoDB 정상). SSM 보관은 `admin-set.py` 수정 뒤 | lab-D007 | `infra/infrastructure.md` 2-1장 |
| lab-Q21 | 확정 | arm64 이미지가 실제 노드에서 도나 | 이 세션은 x86이라 빌드만 확인. 3~4단계에서 Graviton 노드로 확인. 2026-12-04 c7g.large에서 실행·헬스 정상 | lab-D005 | `infra/infrastructure.md` 4장 |
| lab-Q22 | 확정 | 노드그룹 EC2·ALB에 `Service` 태그가 붙나 | 자동으로 붙지 않아 태그 예산에서 빠짐. 노드 실행 템플릿과 LB Controller 기본 태그에 `Service=app-bird-3` 지정. 2026-12-04: LBC `defaultTags` 반영 완료. 관리형 노드그룹 태그는 EC2에 전파되지 않으므로 사용자 2026-12-04: **실행 템플릿 `app-bird-3-node`**(태그 `Service=app-bird-3`·`Env=lab`, 인스턴스·볼륨, 그 밖은 비움) 만들어 둠, 노드그룹에서 선택. 버전 2(2026-12-04): IMDSv2 필수·홉 제한 1(보안 검토) | lab-D013 | `infra/runbook.md` 0-2장 |
| lab-Q23 | 확정 | 파드 안 계산 동시 실행 제한 | `pod/`에서 동기 `POD_MAX_SYNC`(기본 1, 넘으면 즉시 503), 비동기 `POD_MAX_JOBS`(기본 1) + 대기 `POD_MAX_QUEUE`(기본 3, 넘으면 503). 계산 하나가 코어 1개·최대 약 150MB(측정)라 파드 CPU 요청 1.5/상한 2, 메모리 512Mi, 노드 c7g.large에 1개(lab-D014, 사용자 결정 2026-12-03: 1+1+대기 3) | lab-D001 | `infra/infrastructure.md` 4장 |
| lab-Q24 | 이월 | 앱 지표(`/metrics`)와 대기 수 기준 증설 | 사용자 2026-12-03: **7단계에 한다**. `pod/`가 **별도 포트(9090, ALB·Ingress에 연결 안 함)**로 Prometheus 형식 지표를 내보낸다: `pod_jobs_running`, `pod_jobs_waiting`, `pod_jobs_slots`, `pod_jobs_rejected_total`, `pod_jobs_finished_total`(결과별). Prometheus가 파드마다 15~30초 간격으로 가져가고(PodMonitor), 총 대기 수는 `sum(pod_jobs_waiting)`. KEDA Prometheus 스케일러로 `(실행+대기) ÷ 자리 수` 기준 증설. 한계: 메모리 대기열이라 늘린 파드는 새 작업만 받음(2026-12-04 실험: 파드 2개, 한 노드. CPU 요청 1410m/73%·한도 207%. 비동기 계산 0~9×10^13 40초 정상 — **작업 상태는 DynamoDB**(`jobs::status_pk`)라 조회가 어느 파드로 가도 됨, 계산 자체만 받은 파드 메모리에서 돈다. c7g.large 한 노드에는 앱 파드 2개까지), 죽은 파드의 대기 작업은 합계에서 빠짐(근본 해결은 lab-Q26 SQS). 요청 수·지연은 ALB 지표, 로그는 JSON이라 Loki 바로 가능 | lab-D001 | `infra/infrastructure.md` 6장 |
| lab-Q25 | 미결정 | 고정한 버전을 어떻게 올리나 | 기반 이미지·GitHub Action은 Dependabot(`services/app-bird-3/build/image`만, 월 1회 PR). BuildKit(워크플로 변수)과 apt 패키지 버전은 봇이 못 읽어 손으로 올린다 | lab-D010 | `infra/infrastructure.md` 4장 |
| lab-Q26 | 이월 | SQS 대기열 구현(코드·템플릿) | 사용자 2026-12-03: 보류. 8단계(Karpenter·스팟·KEDA) 때 구현, 그 전까지는 `pod/` 메모리 대기열. `infra/infrastructure.md` 4-1장 설계대로 `pod/`의 메모리 대기열을 SQS로 바꾸고 `lab-base`에 큐·DLQ, 앱 역할에 권한. 손으로 만든 뒤 템플릿화(runbook 3장) | lab-D015 | `infra/infrastructure.md` 4-1장 |
| lab-Q27 | 확정 | 이미지가 바뀌면 자동 배포하는 방식 | **A로 확정(사용자 2026-12-04)**: 이미지 CI가 ECR push 뒤 매니페스트 태그를 Git에 커밋 → ArgoCD 자동 동기화(Git이 기준, 되돌리기 = Git 되돌리기, CI는 클러스터 권한 없음). B: ArgoCD Image Updater가 ECR을 보고 반영(Git 커밋 없이도 가능하나 Git과 실제가 달라질 수 있음). 공통: 레지스트리 주소(계정 ID)는 Git에 적지 않고 ArgoCD Application의 kustomize images로 넣음. 함께 정할 것: 이미지 CI 자동(`LAB_IMAGE_AUTO`)을 켤지 | lab-D016 | `infra/infrastructure.md` 5장 |
| lab-Q28 | 확정(방향) | ArgoCD 화면을 서브도메인으로 열지 | **클러스터 완성 후 서브도메인(예: `argocd-lab.nc2030.com`)으로 연다**(사용자 2026-12-04). 그때까지는 port-forward. 이름·연결 방식(ALB 직접 또는 CloudFront)·접근 제한은 그때 정한다. 공개하면 접근 제한(CloudFront Function IP 허용 등)을 함께 둔다. 같은 도메인 하위 경로(`/argocd`)는 앱과 같은 출처라 제외 | lab-D017 | `infra/runbook.md` 4-5장 |
| lab-Q29 | 확정 | `origin-lab`(ALB)으로 CloudFront를 거치지 않고 직접 들어오는 것을 막는 방법(5단계) | **lab-D027**: 관리형 접두사 목록 + 비밀 헤더(사용자 2026-12-04) | lab-D027 | `infra/runbook.md` 4-6장 |
| lab-Q30 | 확정 | port-forward용 사용자 PC 접속 자격 증명(lab-D017) | 사용자 `lab`은 정책상 액세스 키를 스스로 만들 수 없다. 루트가 그날 쓸 키를 만들고 끝나면 지우거나, 다른 방식(IAM Identity Center 등)을 정한다. **사용자 2026-12-04: `aws login`**(콘솔 로그인으로 임시 자격 증명, 고정 키 없음, Identity Center는 복잡해서 안 씀). 준비: 그룹 `lab-operators`에 AWS 관리형 정책 `SignInLocalDevelopmentAccess`(2026-12-04 연결 완료), PC에서 `aws login` 성공(user/lab, 2026-12-04). 클러스터 날 PC에 kubectl. 평소 작업은 CloudShell | lab-D017 | `services/app-bird-3/manual/iam/lab-operators-policy.json` |
| lab-Q31 | 이월 | 도메인 이름 규칙(사용자 주소·원본 주소) | 앱별 매개변수라 언제 정해도 구조는 그대로(lab-D025). 후보: `<앱>.lab.nc2030.com` / `<앱>.origin-lab.nc2030.com`, 기존 calc 주소 유지 여부. 사용자 2026-12-04: 두 번째 앱 추가 때 정한다 | lab-D025 | `infra/infrastructure.md` 10-5 |
| lab-Q32 | 이월 | 노드 고장 때 끊김을 줄일지(노드 2대 + 파드를 노드마다 나눠 배치) | 2026-12-05 실험: 노드 1대 갑자기 종료 → 약 2분 50초 끊김, 파드 2개로는 못 막음. 노드 2대면 거의 안 끊김(스팟 1대 더, 시간당 약 0.03달러). lab은 1대 유지, 8단계(Karpenter)에서 정함 | — | `infra/infrastructure.md` 10-10장 |

## B. 확인할 사실
- [ ] 2026-12-05 Cost Explorer: 2026-12-04 실습 실제 비용(EKS·EC2·ELB, 추정 약 0.4달러, 시간당 약 0.22달러) → infra 10-8 단가 보정. 같은 날 `App` 비용 배분 태그 활성화
  - 2026-12-05 사용자: 비용 할당 태그 `App` 활성(12-05 15:13), `Env`·`Service`는 12-03부터 활성. Cost Explorer 리소스 비용 **0.09달러**(추정 0.4달러보다 낮음). 이는 태그 기준 일부. **필터 없는 총 비용 0.20달러**(12-05 확인, 추정 0.4달러의 절반). 반영 지연(최대 24시간) 가능 → 12-06에 서비스별(EKS·EC2·ELB·VPC)로 다시 보고 infra 10-8 단가 보정.
- [ ] 서울 리전 단가(EKS, c7g.large, ALB, 공인 IPv4, CloudFront 한국 전송)
- [ ] EKS 관리형 ArgoCD(EKS Capabilities)의 요금과 CloudFormation 지원 범위
- [ ] GPU 인스턴스 할당량(신규 계정 기본 0 여부)
- [ ] ElastiCache Serverless 최소 과금
