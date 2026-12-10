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
| lab-D013 | 사람 작업용 권한은 **별도 사용자 `lab`, 그룹 `lab-operators`, 정책 `lab-operators-policy`**(`services/app-bird-3/manual/iam/lab-operators-policy.json`). 루트가 적용, 허용·거부 12개 항목 확인(`infra/runbook.md` 0-1장) | 2026-12-03 |
| lab-D014 | **파드용 코드는 `services/app-bird-2/pod/`에 따로** 둔다. 상용 Lambda용 `backend/`는 바꾸지 않고, 별도 Cargo 작업공간에서 그 라이브러리를 그대로 쓴다. 동시 실행 제한·정상 종료·멈춘 작업 정리·`/api/health`는 여기에만 있다. 이미지 빌드 전용 | 2026-12-03 |
| lab-D015 | **비동기 작업은 SQS 공유 대기열**(일반 큐 + DLQ, `lab-base`). 모든 파드가 한 대기열을 나눠 쓰고 죽으면 다른 파드가 이어받는다. 중복은 조건부 상태 변경으로 멱등 처리. Kafka·DynamoDB 대기열은 비교 후 제외(`infra/infrastructure.md` 4-1장). **구현 시점은 이월(lab-Q26)**: 2026-12-08 8단계 1차에도 하지 않음(lab-D033), 지금은 파드 메모리 대기열 | 2026-12-03 |
| lab-D016 | **ArgoCD 설치(6단계) 뒤에는 ECR에 새 이미지가 올라가면 자동으로 배포**한다(사용자 2026-12-04). 방식은 A: 이미지 CI가 ECR push 뒤 매니페스트 태그를 Git에 커밋 → ArgoCD 자동 동기화(lab-Q27). 구현은 6단계. 4단계 `tmp-apply.sh` 수동 적용은 ArgoCD 전 임시 단계 | 2026-12-04 |
| lab-D017 | **ArgoCD 화면은 외부에 공개하지 않고 port-forward로 본다**(사용자 2026-12-04): 사용자 PC에서 `kubectl -n argocd port-forward svc/argocd-server 8080:80` → `http://localhost:8080`. CloudShell에서는 브라우저로 열 수 없어 상태는 명령으로 본다. `lab.nc2030.com/argocd`는 공개 앱과 같은 출처라 쓰지 않는다. 클러스터 완성 후에는 서브도메인으로 연다(lab-Q28, 세부는 그때) | 2026-12-04 |
| lab-D018 | **매니페스트 검사 CI는 배포와 따로 돌고, 작업 브랜치에서 먼저 돌려 통과할 때만 main 병합을 제안한다(방식 B). 작업 브랜치에서만 돈다**(사용자 2026-12-04). main 보호 규칙·PR 필수(방식 C)는 쓰지 않는다. 저장소 변수 `LAB_MANIFESTS_AUTO=false`로 끈다 | 2026-12-04 |
| lab-D019 | **ArgoCD 저장소 읽기는 읽기 전용 배포 키로 한다. 이를 위해 GitHub 조직 `ncroud`의 배포 키 금지 정책을 풀었다**(사용자 2026-12-04). 대안이던 GitHub App(권장, 만료 없음)·개인 토큰(만료 있음)은 쓰지 않는다. 조직 전체 저장소에서 배포 키를 추가할 수 있게 되므로, lab을 끝내면 키를 지우고 정책을 다시 끈다 | 2026-12-04 |
| lab-D020 | **배포 키의 노출 범위를 줄인다**(사용자 2026-12-04): ① 사용자 `lab`의 SSM 읽기를 `/app-bird-3/*`와 AWS 공개 값(`/aws/service/*`)으로 좁힌다(전에는 모든 파라미터). ③ 키는 클러스터를 쓰는 기간에만 두고, 클러스터를 지우는 날 GitHub·SSM에서 같이 지운다. 매니페스트 별도 저장소 분리(②)는 하지 않는다 | 2026-12-04 |
| lab-D021 | **다중 앱 구조**(사용자 2026-12-04): 도메인 1:1 앱(폴더 `cluster/apps/<앱>` = 네임스페이스 `lab-<앱>`) 1:N 서비스. ArgoCD ApplicationSet(`apps`·`platform`)이 폴더마다 앱 등록. ALB 1개 공유(Ingress 그룹), 노드 공유(늘릴 땐 개수, 프리픽스 위임). 앱별 ECR·파드 역할. calc도 이 구조로 옮긴다. 이미지 CI 공용화는 두 번째 앱 때 (`infra/infrastructure.md` 10-1) | 2026-12-04 |
| lab-D022 | **IaC 스택 구성과 규칙 5개**(사용자 2026-12-04): base / cluster(켰다 껐다, Pod Identity 연결을 앱 목록으로 반복 생성) / app / app-data(보존) / app-edge(us-east-1). 이름은 앱 이름으로, 보존과 삭제 자원 분리, Git에 ARN·계정 ID 없음, 앱 목록 기준은 Git 폴더, 클러스터 삭제 전 Ingress 정리. CloudFormation 유지 (10-2) | 2026-12-04 |
| lab-D023 | **비용 규칙**(사용자 2026-12-04): 클러스터·ALB 공유, 쓸 때만 켬, 태그 `Service`·`App`, calc CPU requests 1500m→500m(limits 2, **2026-12-06 700m로 바뀜**, lab-Q37), lab 노드 최소 1개, 삭제 후 ALB·EIP·EC2 0 확인, Spot은 Karpenter 단계에서 앱 노드만 (10-3) | 2026-12-04 |
| lab-D024 | **앱 단위 추가·삭제**(사용자 2026-12-04): 정해진 순서(스택→이미지→폴더 / 폴더→확인→연결 제거→스택)를 `add-app.sh`·`remove-app.sh`로 묶음. 서비스만 내리기와 완전 삭제(data 스택) 구분. ApplicationSet 정리 finalizer, external-dns `sync` + TXT 소유 표시 (10-4) | 2026-12-04 |
| lab-D025 | **도메인은 앱별 매개변수**(사용자 2026-12-04): 규칙은 미정(lab-Q31). 원본 인증서는 앱 스택이 앱 도메인으로 만듦(25개 넘으면 와일드카드). CloudFront 인증서는 화면 있는 앱의 us-east-1 스택 (10-5) | 2026-12-04 |
| lab-D026 | **첫 앱 이름은 `lab`, 네임스페이스는 `app-bird-3` 유지**(사용자 2026-12-04): 폴더 `cluster/apps/lab/`, ECR `app-bird-3/lab`, 파드 역할 `app-bird-3-lab`, 태그 `App=lab`. lab-D021의 네임스페이스 규칙 `lab-<앱>`은 기본값이고 앱마다 바꿀 수 있다(AppProject 허용 목록에 추가) | 2026-12-04 |
| lab-D027 | **ALB 직접 접속을 막고 CloudFront로만 들어오게 한다**(사용자 2026-12-04, lab-Q29): ① ALB 보안 그룹은 CloudFront 원본용 관리형 접두사 목록만 허용(IngressClassParams로 모든 Ingress에 강제, 0.0.0.0/0 규칙 없음) ② CloudFront가 붙이는 비밀 헤더 `X-Origin-Verify`가 맞을 때만 ALB 규칙이 앱으로 보냄(없으면 404). 값은 SSM `/app-bird-3/origin-verify`에만 두고 install.sh가 ApplicationSet에 넣음(Git에 없음). VPC 원본(ALB 내부용)은 클러스터를 다시 만들 때마다 CloudFront 원본을 다시 만들어야 해서 쓰지 않음 | 2026-12-04 |
| lab-D028 | **비용 태그 키는 `Service`로 통일**(2026-12-04, Claude 실수 정정): 비용 할당 태그로 활성화된 키는 `Service`(runbook 0-2, ECR). runbook 2·3단계와 lab-D023·ALB 태그에 `Project`로 잘못 적었던 것을 `Service=app-bird-3`로 고침. 앱별은 `App=<앱>`(비용 할당 태그로 활성화 필요) | 2026-12-04 |
| lab-D029 | **자동화 경로: CloudFormation → `install.sh`, 나중에 GitHub Actions로.** 클러스터 켜기 = ① `aws cloudformation deploy`(VPC·EKS·실행 템플릿·노드그룹·Pod Identity, 완료 대기) ② `aws eks update-kubeconfig` ③ `bash install.sh`(ArgoCD 부트스트랩, 이후 깃에서 자동 배포) ④ `/api/health` 확인. 끄기 = Ingress 삭제 → 스택 삭제. 순서: 손으로 만들고 기록 → 템플릿 → CloudShell `up.sh`로 검증 → 같은 스크립트를 GitHub Actions(수동 실행만)로. CI는 ECR용 `app-bird-3-ci`와 분리한 배포 역할(예: `app-bird-3-deploy`) + 템플릿 안 EKS 접근 항목. helm은 클러스터 밖(CloudShell·CI)에서 부트스트랩 때만 쓰고 노드에 두지 않는다(노드는 교체되고, 관리자 권한을 노드에 주지 않기 위해). 관리형 ArgoCD(EKS Capabilities)는 요금·CFN 지원 확인 뒤 대안 | 2026-12-04 |
| lab-D030 | **테이블이 없으면 같은 이름으로 자동 생성 + 관리자 자동 등록. PITR은 쓰지 않는다.** `app-<앱>-data` 스택이 `app-bird-3-data`를 만든다(있으면 그대로, 삭제 방지). 관리자 아이디·argon2id 해시는 SSM SecureString `/app-bird-3/lab/admin`에 보관(비밀번호는 어디에도 저장 안 함) → 켜기 때 관리자 항목이 **없을 때만** 등록(여러 번 실행해도 같음). `admin-set.py`가 비밀번호를 바꿀 때 SSM 값도 같이 바꾸게 고친다. 세션·잠금·그 밖 데이터는 빈 상태로 시작(복구 안 함). 구현은 IaC 템플릿 때 | 2026-12-04 |
| lab-D031 | **값은 두 곳**: 공통 `services/app-bird-3/settings.yaml`, 앱별 `cluster/apps/<앱>/app.yaml`(`aws:`·`allowFrom`). `appDefaults`는 앱이 덮어쓸 수 있다. 템플릿·스크립트에는 값이 없고 `ops/config.py`만 읽는다. 앱 사이는 기본 차단(원본: 앱별 비밀 헤더, 파드: NetworkPolicy), 허용은 설정으로. 스팟은 클러스터 단위(`cluster.capacity`), **앱별 스팟은 Karpenter 단계에서**(노드그룹 분리는 하지 않음) | 사용자 2026-12-05 |
| lab-D032 | **값 일치 규칙**(사용자 2026-12-08: "settings.yaml은 공통값을 모아 빠뜨리지 않고 일치성을 높이려는 것"). 값은 **두 곳 이상에 있고, 어긋나면 조용히 고장나는 것만** `settings.yaml`·`app.yaml`을 기준으로 삼는다. 한 파일에만 있는 값은 그 파일이 기준(옮기면 두 곳이 될 뿐). 기준 값은 셋 중 하나로 반드시 맞춘다: ① `up.sh`가 켤 때 스택에 넘김 ② `config.py gen`이 파일 생성(파일 전체가 값으로 정해질 때, 예 NetworkPolicy·앞으로 Karpenter NodePool) ③ `config.py check`가 손으로 쓴 파일의 복사본을 비교(값 하나가 박혀 있을 때, 예 리전·원본 도메인·external-dns 영역). AWS에 있어야 아는 값은 `check-keep pre`가 비교(Loki 버킷). 경로가 없는 값은 `settings.yaml`에 넣지 않는다. 바뀔 일 없는 값(저장소 주소, 노드 라벨 이름)은 두되, 빠뜨리기 쉬운 것은 누락 검사(플랫폼 부품 `nodeSelector`). 근거 표: `infra/infrastructure.md` 10-15 | 2026-12-08 |
| lab-D034 | **EKS 앱의 사용량 한도**(사용자 2026-12-09, lab-Q43): Lambda용 한도 중 EKS에서 실제 비용과 맞지 않는 것은 lab 덮어쓰기(`build/config/lab-overrides.yaml`)로 뺀다. 앱 코드(app-bird-2와 공유)는 고치지 않는다. ① 하루 계산량 `limits.dailyGbSeconds` → **50,000(상용 5,000의 10배**, 사용자 2026-12-09. 처음 제안은 1,000,000,000으로 사실상 끄기, 코드에 "0 = 끔"이 없어 0은 즉시 차단). 앱 전체 합계(DynamoDB 항목 하나). 넘치는 비용은 Karpenter CPU 상한(4코어)·KEDA 최대(6)가 맡음 ② 비용 상한 `costCap`은 유지하되 Lambda 가격(`lambdaGbSecond`·`lambdaRequest`)을 0 → DynamoDB·CloudFront 실제 비용만 셈(하루 $2·한 달 $30) ③ IP당 분당 한도 `limits.ipPerMinute` 30은 유지(한 사람이 파드 자리를 독차지하지 않게) → **보충 2026-12-09(사용자): 600으로 올림**(실험 19: 한 IP 6동시 시험이 429에 막혀 파드 6개 못 감. 운영이면 30으로 되돌림, infra 11장) ④ 자동 차단 `guard.stopStage`는 전부터 off. 계기: 12-09 부하 시험 429 `daily`(실험 16) | 2026-12-09 |
| lab-D035 | **KEDA 두 번째 기준: 작업 자리 사용률**(사용자 2026-12-09, lab-Q24): CPU 기준(100%·60초)과 **OR**. 사용률 = Σ(동기 계산 중 + 비동기 계산 중 + 비동기 대기) ÷ Σ(동기 자리 + 비동기 자리) × 100, 모든 파드 합계. **목표 75%, 90초 유지**(PromQL `min_over_time(...[90s])`로 90초 내내 넘을 때만, HPA 공통 대기 60초와 별개). 필요 파드 = 지금 × 사용률/75(올림, 최대 6). 역할: 늘리기 시작은 CPU가 먼저(계산 1개 ≈ 1코어 ≈ 요청 대비 140%), 이 기준은 많이 밀렸을 때 한 번에 충분히 늘리기(CPU는 파드당 2코어 상한에서 멈춤). lab 파드 자리: 동기 3·비동기 1·대기 1. 미정: 503 거절 기준(제안 1분 3건), `POD_MAX_SYNC` 3 → 2 검토. 구현 전(`/metrics` 없음) | 2026-12-09 |
| lab-D036 | **만들기·지우기 자동화 범위**(사용자 2026-12-10): 자원을 ① 반드시 손(처음 한 번: `lab` 사용자·권한, GitHub OIDC·CI 역할 첫 생성, 도메인·호스팅 영역, 예산·비용 태그 활성화, GitHub 저장소 설정) ② 자동으로 나눈다. **만들기**: ①만 된 상태에서 `up.sh` 하나로 전부, 멱등(없으면 만들고 있으면 바뀐 것만, CloudFormation `deploy`). **지우기**: 기본 `down.sh` = **비용 드는 것 전부**(cluster: EKS·노드·EBS·공인 IP·ALB·Karpenter 노드, 지금과 같음), 나머지는 선택 — 단계별(`--to app` / `--to data` / `--all`, 이름은 예), `--all` = ① 빼고 전부. 데이터 단계는 백업 후·이름 직접 입력 확인. 근거: base~app은 꺼 둔 동안 비용 거의 0(NAT·시간당 엔드포인트 없음, S3·DynamoDB 게이트웨이 엔드포인트 무료). 운영에서는 `--to data`·`--all` 막음(infra 11장). 할 일은 lab-Q44. **보충(사용자 2026-12-10)**: (a) 남김(Retain) 자원은 남은 채 두거나 `--purge <목록>|all`로 골라 지움(데이터는 백업 뒤), `up.sh`는 자원마다 스택에 있음→갱신 / 자원만 남음→가져오기 또는 멈춤 / 없음→새로 만듦(데이터는 백업에서 복원). (b) 남은 자원 처리를 실행 때 고름: `--orphan stop`(기본, 이름·할 일 안내 후 멈춤) / `--orphan import`. (c) **손으로 할 것 목록**을 파일 하나(예: `ops/manual.yaml`: 이름·하는 곳·확인 명령·어느 단계에 필요한지)로 두고, `up.sh`·`down.sh` 시작에 ✅/❌ 표로 보이며, 각 단계 시작 전에 그 단계에 필요한 항목만 다시 확인(❌면 그 단계에서 멈추고 할 일 안내), `--list`에도 표시. 지우기에서는 손 항목은 건드리지 않고 남았는지 확인. (d) 자동화 범위 확인 2단계: 태그 `Service=app-bird-3` 자원 전체 조회를 스택·손 목록과 대조(구멍 찾기) → 한 바퀴(`--all --purge all` → `up.sh`) 앞뒤 조회 비교. (c 고침, 사용자 2026-12-10) 손으로 할 것·남아야 할 것·앱 이미지가 빠지면 check 단계에서는 **경고만** 하고 지나가고, **cluster 단계 직전에 다시 확인해 빠졌으면 멈춤**(비용 나기 전 한 곳, 단계마다 멈추지 않음). 단 멈추는 것은 **클러스터 기동에 꼭 필요한 것**(`needed: true`: lab 사용자, Route 53 영역, 배포 키 SSM·GitHub 등록, check-keep 항목, 앱 이미지)만, 꼭 필요하지 않은 것(OIDC·CI 역할·CI 시크릿·예산·ECR 수명 주기)은 꼭 손/일부러 남김과 상관없이 알림만 하고 진행(사용자 2026-12-10). CI 역할은 그래서 check-keep에서 뺌. 목록 `ops/manual.yaml`, 확인 `ops/check/check-manual.sh`. (f) **백업(사용자 2026-12-10)**: 지울 때 백업하는 것은 **DynamoDB만**(나머지는 Git·CI로 다시 만들거나 버리는 로그, 필요하면 그때 추가). DynamoDB를 지울 때만 테이블 전체를 JSON으로 읽어 백업 버킷(별도 스택 `app-bird-3-backup`, 지우기 대상 아님)에 **지운 날짜·시각을 이름에 넣어**(예: `dynamodb/<테이블>/20261210T033422Z.json`) 저장하고 개수·크기 확인 뒤 지움. 다시 만들 때 빈 테이블에 되살림(가져오기 없이): `up.sh` data 단계에서 스택이 빈 테이블을 만든 뒤 **테이블이 비어 있고 백업이 있으면** 가장 최근(또는 `--restore <날짜>`, 안 하려면 `--restore none`) 백업 JSON(DynamoDB 타입 형식 그대로)을 25개씩 써 넣고 건수 확인·표시. 데이터가 있으면 덮어쓰지 않음, 키 구조가 달라 실패하면 멈춤, 백업이 없으면 빈 채로 진행(admin 단계가 관리자 등록, 되살린 경우는 이미 있어 건너뜀). (g) **다시 빌드되는 것은 백업 안 함(사용자 2026-12-10)**: ECR 앱 이미지·프런트엔드 화면 파일은 Git 워크플로(`app-bird-3-image`·`app-bird-3-frontend`)만 실행하면 다시 생김 → 지울 때 백업 없이 "지움(다시 만들기: 워크플로 이름)"을 표시하고 지운 기록(무엇·언제·어느 명령)을 백업 버킷 `deleted/`에 남김. 다시 켤 때 없으면 **왜 없는지(그 기록) + 어느 워크플로를 실행하면 되는지** 설명: 앱 이미지는 클러스터에 꼭 필요해 cluster 직전에 멈춤, 화면 파일은 알림만(클러스터와 상관없음). (h) **완전 기본은 시작하자마자 확인(사용자 2026-12-10)**: 루트 계정만 있는 백지에서도 `up.sh`는 맨 처음 완전 기본(`needed: start`: 실행자가 `lab`, 그리고 **루트가 해야 하는 것 전부** — `lab` 사용자·정책, Route 53 영역, GitHub OIDC 공급자, 예산; 목록 맨 앞)을 확인해 빠지면 안내하고 **아무것도 만들지 않고 멈춤**. 손으로 할 것만 먼저(runbook 0장), 준비 스크립트(bootstrap)는 나중. 그 밖의 손 항목은 (c)대로. (e) 조회(자원 전체 목록)는 켜기·끄기에 넣지 않고 **따로 실행**(사용자 2026-12-10, 실측 26.6초): 한 바퀴 검증 앞뒤, 의심될 때, 큰 변경 뒤. 켜기·끄기의 필수 점검은 지금처럼 check-keep | 2026-12-10 |
| lab-D037 | **KEDA 세 번째 기준: 503 오류율 + 앱 앞 프록시**(사용자 2026-12-10): CPU 기준과 **OR**로 "앱 503 ÷ 요청 5% 이상, 2분 유지, 1분 요청 20건 이상일 때만". 데이터는 **앱을 고치지 않고** 파드에 Envoy 사이드카(native sidecar, `envoyproxy/envoy:distroless-v1.40.2`)를 붙여 응답 코드별 개수를 Prometheus로(PodMonitor). 경로: ALB → 프록시 8081 → 앱 127.0.0.1:8080, 지표 9901 `/stats/prometheus`만 밖에 열고 관리 기능은 파드 안(127.0.0.1:9902). ALB 헬스 검사는 앱 포트 8080으로 바로(오류율에서 빠지게). CPU 기준은 앱 컨테이너만(`containerName: api`). 프록시 50m/64Mi, 헤더 그대로(앱은 `CloudFront-Viewer-Address`로 IP). 검토한 다른 길: ALB 지표(KEDA CloudWatch는 나눗셈 못 함·2~4분 늦음), Loki(앱이 503 로그를 안 남김), 앱 지표(앱 수정 — 사용률 lab-D035는 여전히 이 방식이 필요). 근거 시험: 12-10 부하에서 503은 늘리기 직전 2분에만(10%·20%), CPU 기준과 같은 때 → 효과는 다음 시험으로 확인 | 2026-12-10 |
| lab-D033 | **Karpenter 1차**(사용자 2026-12-08): 기존 앱 노드그룹 1대는 그대로, **넘치는 파드만큼만** Karpenter가 앱 노드를 더 띄운다. 노드 종류는 `cluster.nodeTypes`를 따름(**xlarge 뺌**, large만), 스팟, arm64. **CPU 상한 4코어**(large 2대 → 앱 파드 2+4=6, KEDA 최대와 같음). **합치기 WhenEmptyOrUnderutilized·5분**(사용자 2026-12-08 바꿈: 처음 WhenEmpty): Karpenter 노드의 파드를 다른 노드(노드그룹 포함) 남는 자리로 옮길 수 있으면 옮기고 그 노드를 지운다 → 기존 노드 회수 때 Karpenter 노드가 먼저 떠 노드그룹 새 노드가 비는 경우, KEDA가 노드그룹 쪽 파드를 먼저 줄인 경우를 정리. 앱 파드는 "가능하면 노드그룹 노드"(선호 노드 친화성 `eks.amazonaws.com/nodegroup In [app-bird-3-system]`. 처음 쓴 `karpenter.sh/nodepool DoesNotExist`는 Karpenter가 파드를 무시해 12-09 바꿈, 실험 15). 스팟끼리 바꾸기는 Karpenter 기본값이 꺼짐 → 지우기만. **SQS·EventBridge(스팟 중단 알림)는 쓰지 않는다(A안)**: Karpenter는 늘리고 줄이는 데 SQS가 필요 없고, 중단 예고는 aws-node-termination-handler가 drain(관리 노드 로그 보호는 그대로) → 쫓겨난 파드가 대기 → Karpenter가 새 노드(약 1분 늦음, 처리 능력 문제이지 로그 문제가 아님). 1분 공백이 문제로 보이면 그때 SQS를 넣고, 그때는 Karpenter 노드에서 termination-handler를 뺀다(둘이 같은 노드를 처리하면 충돌). 관리 노드 이중화·Loki 2개는 다음 차례. 규칙(NodePool·EC2NodeClass)은 `config.py gen`이 `settings.yaml` `cluster.karpenter`에서 만든다(lab-D032 ②) | 2026-12-08 |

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
| 2026-12-04 | lab-D020 추가(사용자: SSM 읽기 범위 축소, 키는 클러스터 기간에만) |
| 2026-12-04 | lab-D021~D025 추가(사용자: 다중 앱 구조, IaC 스택·규칙, 비용 규칙, 앱 단위 추가·삭제, 도메인 매개변수) |
| 2026-12-04 | lab-D026 추가(사용자: 첫 앱 이름 lab, 네임스페이스 app-bird-3) |
| 2026-12-04 | lab-D027 추가(사용자: ALB 직접 접속 차단, CloudFront로만, lab-Q29 확정) |
| 2026-12-04 | lab-D028 추가(태그 키 Service로 통일, Claude 실수 정정) |

| 2026-12-04 | lab-D029 추가(사용자: CloudFormation→install.sh→GitHub Actions 자동화 경로) |
| 2026-12-04 | lab-D030 추가(사용자: 테이블 자동 재생성·관리자 자동 등록, PITR 안 씀) |
| 2026-12-05 | lab-D031 추가(사용자: 값 구조화·앱 간 기본 차단, 앱별 스팟은 Karpenter 때) |

| 2026-12-08 | lab-D032 추가(사용자: 값 일치 규칙, config.py check에 리전·원본 도메인·플랫폼 nodeSelector, check-keep에 Loki 버킷 비교) |
| 2026-12-08 | lab-D033 추가(사용자: Karpenter 1차, xlarge 뺌·CPU 4코어, SQS 없이 A안) |
| 2026-12-08 | lab-D033 바꿈(사용자: 합치기 WhenEmptyOrUnderutilized, 앱 파드 노드그룹 우선 선호) |
| 2026-12-09 | lab-D033 보완(사용자: 1안, 선호 규칙 라벨을 eks.amazonaws.com/nodegroup으로, 실험 15) |
| 2026-12-09 | lab-D034 추가(사용자: EKS 앱 하루 계산량 한도 10배(50,000), 비용 상한은 Lambda 가격만 0, IP당 한도 유지) |
| 2026-12-09 | lab-D034 보충(사용자: IP당 분당 한도 30 → 600, 부하 시험용) |
| 2026-12-09 | lab-D035 추가(사용자: KEDA 사용률 기준 75%·90초, CPU와 OR) |
| 2026-12-10 | lab-D037 추가(사용자: 503 오류율 5%·2분 기준, 앱 수정 없이 Envoy 프록시) |
| 2026-12-10 | lab-D036 보충(e): 자원 전체 조회는 켜기·끄기와 따로 실행(26.6초) |
| 2026-12-10 | lab-D036 보충(`--purge`, `--orphan stop|import`, 손으로 할 것 목록·단계별 확인, 범위 확인 2단계) |
| 2026-12-10 | lab-D036 추가(사용자: 손으로 할 것 외 만들기 완전 자동·멱등, 지우기는 비용 드는 것 필수 + 나머지 선택/전부) |
