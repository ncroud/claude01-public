# app-bird-3 켜기·끄기 자동화 (lab-D029)

손으로 하던 runbook 4-4(켜기)·4-4 F(끄기)를 단계로 나눈 스크립트. **단계를 골라 일부만 자동, 일부는 손으로** 할 수 있다. 단계별 손 방법은 `../manual/README.md`.

## 파일
| 파일 | 역할 |
|---|---|
| `up.sh` | 켜기 단계 |
| `down.sh` | 끄기 단계 |
| `check/` | `check-keep.sh pre|post`(남아야 할 것·남을 위험), `check-cfn.py`(템플릿 정책 = iam JSON) |
| `steps.sh` | 공통: 단계 선택 옵션, 스택 배포 함수 |
| `app-config.py` | 앱 목록·값을 `cluster/apps/*/app.yaml`의 `aws:`에서 읽고 검사 |
| `admin-seed.py` | 관리자 항목이 없으면 SSM `/app-bird-3/<앱>/admin`에서 넣기(값 출력 안 함) |

## 단계
| up.sh | 하는 일 | | down.sh | 하는 일 |
|---|---|---|---|---|
| check | 값 검사 + check-keep pre | | apps | ApplicationSet apps 삭제 |
| base | base 스택 | | alb | ALB 0개 대기(최대 5분) |
| data | 앱별 테이블·ECR | | dns | origin 레코드 삭제 확인 |
| edge | 앱별 us-east-1 인증서(web만) | | cluster | cluster 스택 삭제 |
| app | 앱별 역할·CloudFront | | check | check-keep post |
| cluster | EKS(15~20분) | | | |
| kubeconfig | 연결 + 노드 Ready | | | |
| argocd | install.sh | | | |
| admin | 관리자 자동 등록(`admin: true`) | | | |
| verify | /api/health 200, ALB 직접 접속 차단 | | | |

## 옵션 (up·down 같음)
```bash
bash services/app-bird-3/ops/up.sh --list                 # 단계 목록
bash services/app-bird-3/ops/up.sh --dry-run              # 실행 없이 순서만
bash services/app-bird-3/ops/up.sh --pause                # 단계마다 멈춤: Enter 실행 / s 건너뜀(손으로) / q 중단
bash services/app-bird-3/ops/up.sh --skip argocd,admin    # 이 단계는 손으로
bash services/app-bird-3/ops/up.sh --only cluster,kubeconfig
bash services/app-bird-3/ops/up.sh --from argocd          # 중간부터 다시
APP=lab bash services/app-bird-3/ops/up.sh --only app     # 한 앱만
```
환경 변수: `K8S_VERSION`(없으면 기존 값 → 기본 버전), `DEPLOY_ROLE`(배포 역할), 처음 base 배포 때 `SUBNET_C`·`SUBNET_D`.

## 손으로 남는 것 (자동화하지 않음)
- 비밀 값 넣기: SSM `origin-verify`, `/app-bird-3/<앱>/admin`(`admin-set.py --save-ssm`), 배포 키(lab-D020).
- 처음 한 번 Q07(가져오기/새로 만들기), 비용 확인, main 병합.

## 앱 추가 (각 앱 README.md 맨 위 "구성" 표는 app.yaml에서 자동 생성, CI가 최신인지 검사)
1. `bash services/app-bird-3/cluster/tools/add-app.sh <앱> ...` → 새 `app.yaml`의 `aws:` 블록에서 필요한 줄 주석 해제.
2. `python3 services/app-bird-3/ops/app-config.py check`
3. `APP=<앱> bash services/app-bird-3/ops/up.sh --only data,edge,app` → 클러스터가 켜져 있으면 `--only cluster`(Pod Identity 추가).
4. 점검(`check-keep.sh`)·끄기(`down.sh`)는 app.yaml을 읽어 앱마다 반복하므로 고칠 것 없음.

### 도메인
| 경우 | 할 일 |
|---|---|
| `nc2030.com` 아래 새 이름 | `web:`에 이름만. `external-dns/values.yaml` `domainFilters`에 originDomain 한 줄(빠지면 check가 알려 줌) |
| 다른 도메인 | (손) Route 53 호스팅 영역 준비 → `web.hostedZoneId`에 영역 ID → `values.yaml`에 `--zone-id-filter=<ID>` 한 줄 → `up.sh --only base`(external-dns 권한에 영역 추가) |

ALB는 몇 개 앱·도메인이든 1대(`group.name: app-bird-3`), 앱마다 늘어나는 것은 인증서·CloudFront·ALB 규칙 하나.
