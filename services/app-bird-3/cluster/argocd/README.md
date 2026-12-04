# app-bird-3 ArgoCD (6단계)

| 파일 | 내용 |
|---|---|
| `values.yaml` | Helm 차트 값(최소 구성, 외부 노출 없음) |
| `project.yaml` | AppProject `app-bird-3`: 저장소 `claude01`, 네임스페이스 `app-bird-3`만 |
| `application.yaml` | Application `app-bird-3-calc`: main의 `services/app-bird-3/cluster/apps/calc/base`를 자동 동기화(prune, selfHeal). `__REGISTRY__`는 `install.sh`가 넣음 |
| `install.sh` | 설치·자격 증명·앱 연결·동기화 확인(여러 번 실행해도 같음) |

흐름(lab-D016 방식 A): 이미지 CI → ECR push → main에 태그 커밋 → ArgoCD가 약 2분 안에 감지 → 파드 교체.

저장소가 비공개라 ArgoCD는 **읽기 전용 배포 키**(GitHub deploy key)로 읽는다. 키는 SSM `/app-bird-3/argocd/deploy-key`(SecureString)에만 두고, 대화·문서·저장소에 적지 않는다. 준비 절차는 `docs/services/app-bird-3/infra/runbook.md` 4-5장.

클러스터 없이 확인한 것: YAML 문법, 차트 값 이름(차트 10.20.4 파일과 대조). 실제 설치·동기화는 클러스터가 생긴 날 확인한다.
