# app-bird-3 켜기·끄기 자동화 (lab-D029)

손으로 하던 runbook 4-4(켜기)·4-4 F(끄기)를 단계로 나눈 스크립트. **단계를 골라 일부만 자동, 일부는 손으로** 할 수 있다. 단계별 손 방법은 `../manual/README.md`.

## 값은 두 곳 (템플릿·스크립트에는 값이 없다)
| 파일 | 담는 것 | 바꾸는 예 |
|---|---|---|
| `../settings.yaml` | **공통값**: 이름·리전·태그, 네트워크, 클러스터(버전·노드 종류·수·운영자·배포 역할), 비밀 위치, `appDefaults`(앱 기본값) | 노드 2대로: `cluster.nodeDesired: 2` / 관측 노드 끄기: `cluster.opsNodes: null` |
| `../cluster/apps/<앱>/app.yaml` `aws:` | **앱별 값**: 서비스 계정·테이블·관리자·화면 도메인 | 새 앱, 도메인 |

- **커스터마이징**: `appDefaults`의 키(`ecrKeepImages`, `web.hostedZoneId`)는 앱 `aws:`에 같은 키를 쓰면 그 앱만 바뀐다. 클러스터 전체 값(리전·노드 등)은 앱별로 바꿀 수 없다(클러스터가 하나).
- 보기: `python3 services/app-bird-3/ops/config.py show` — 최종 값과 "← 공통 기본값" 표시.
- 검사: `config.py check`(CI·up.sh 첫 단계). 형식, arm64 노드, 앱 키, external-dns 일치, 앱 README 최신, 값 복사본 일치(리전·원본 도메인·플랫폼 nodeSelector, lab-D032).
- 이번 한 번만: 환경 변수 `K8S_VERSION`, `APP`.
- 이름 `app-bird-3`는 자원 이름에 박혀 있는 정체성이라 바꾸는 값이 아니다(바꾸면 다른 플랫폼).

## 준비
CloudShell에 PyYAML이 없으면 한 번: `pip3 install --user pyyaml` (`config.py`가 씀).

## 파일
| 파일 | 역할 |
|---|---|
| `up.sh` | 켜기 단계 |
| `down.sh` | 끄기 단계 |
| `check/` | `check-keep.sh pre|post`(남아야 할 것·남을 위험), `check-cfn.py`(템플릿 정책 = iam JSON), `check-paths.py`(스크립트·문서가 가리키는 파일이 있는지, CI) |
| `steps.sh` | 공통: 단계 선택 옵션, 스택 배포 함수 |
| `config.py` | settings.yaml + app.yaml을 합쳐 읽고 검사(값의 유일한 통로) |
| `admin-seed.py` | 관리자 항목이 없으면 SSM `/app-bird-3/<앱>/admin`에서 넣기(값 출력 안 함) |
| `bootstrap-root.sh` · `bootstrap-lab.sh` | 처음 준비 2단계(루트)·4단계(lab) 자동화, 멱등, `--dry-run`(lab-D036 m) |
| `orphan.py` | 스택 없이 남은 남김 자원 찾기·가져오기(up.sh `--orphan stop\|import`, lab-Q44 ③) |
| `check/inventory.py` | 자원 전체 조회(소속: 스택·손·⚠ 스택 밖), `--save`·`--diff`(lab-Q44 ⑫) |

## 단계
| up.sh | 하는 일 | | down.sh | 하는 일 |
|---|---|---|---|---|
| check | 값 검사 + check-keep pre | | apps | ApplicationSet apps 삭제 |
| base | base 스택 | | alb | ALB 0개 대기(최대 5분) |
| data | 앱별 테이블·ECR | | karpenter | Karpenter 앱 노드 0대 대기(최대 5분) |
| edge | 앱별 us-east-1 인증서(web만) | | dns | origin 레코드 삭제 확인 |
| app | 앱별 역할·CloudFront | | cluster | cluster 스택 삭제 |
| cluster | EKS(15~20분) | | check | check-keep post |
| kubeconfig | 연결 + 노드 Ready | |  |  |
| argocd | install.sh | |  |  |
| admin | 관리자 자동 등록(`admin: true`) | |  |  |
| verify | /api/health 200, ALB 직접 접속 차단 | |  |  |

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
처음 base 배포 전 `settings.yaml` `network.subnetCidrC·D`를 실제 값으로 채운다.

## 손으로 남는 것 (자동화하지 않음)
- 비밀 값 넣기: 앱별 SSM 비밀 헤더(`manual/README.md`), `/app-bird-3/<앱>/admin`(`admin-set.py --save-ssm`), 배포 키(lab-D020).
- 처음 한 번 Q07(가져오기/새로 만들기), 비용 확인, main 병합.

## 앱 추가 (각 앱 README.md 맨 위 "구성" 표는 app.yaml에서 자동 생성, CI가 최신인지 검사)
1. `bash services/app-bird-3/cluster/tools/add-app.sh <앱> ...` → 새 `app.yaml`의 `aws:` 블록에서 필요한 줄 주석 해제.
2. `python3 services/app-bird-3/ops/config.py check`
3. `APP=<앱> bash services/app-bird-3/ops/up.sh --only data,edge,app` → 클러스터가 켜져 있으면 `--only cluster`(Pod Identity 추가).
4. 점검(`check-keep.sh`)·끄기(`down.sh`)는 app.yaml을 읽어 앱마다 반복하므로 고칠 것 없음.

### 도메인
| 경우 | 할 일 |
|---|---|
| `nc2030.com` 아래 새 이름 | `web:`에 이름만(originDomain은 `origin-`으로 시작). 다른 파일은 고칠 것 없음 |
| 다른 도메인 | (손) Route 53 호스팅 영역 준비 → `web.hostedZoneId`에 영역 ID → `values.yaml`에 `--zone-id-filter=<ID>` 한 줄 → `up.sh --only base`(external-dns 권한에 영역 추가) |

**앱 사이 연결**: 기본 차단(NetworkPolicy, `settings.yaml` `cluster.networkPolicy`). 다른 앱이 이 앱 파드에 들어와야 하면 이 앱 `app.yaml`에 `allowFrom: [그 앱]` → `config.py gen`.

ALB는 몇 개 앱·도메인이든 1대(`group.name: app-bird-3`), 앱마다 늘어나는 것은 인증서·CloudFront·ALB 규칙 하나.
