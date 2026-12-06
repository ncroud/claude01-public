# app-bird-3 트러블슈팅

실제로 겪은 문제를 증상 → 원인 → 확인 → 해결 순서로 적는다. 명령은 CloudShell(사용자 `lab`, 서울), 저장소 맨 위 `~/claude01` 기준.
비밀 값·계정 ID는 적지 않는다. 새 문제를 만나면 같은 형식으로 덧붙인다.

## 목차
| # | 증상 | 단계 |
|---|---|---|
| 1 | 파드 `CreateContainerConfigError` (`runAsNonRoot` … non-numeric user) | 4 |
| 2 | CloudFront `502` / "Failed to contact the origin" | 5 |
| 3 | external-dns가 레코드를 안 만듦 (`filter for domains: []`) | 5 |
| 4 | `kubectl apply --dry-run=server`가 `namespaces "app-bird-3" not found` | 4 |
| 5 | `kubectl get nodes`가 `No resources found` | 3 |
| 6 | `kubectl scale`로 바꾼 파드 수가 곧 되돌아감 | 6 |
| 7 | CloudShell `git pull`이 "divergent branches"로 실패 | 공통 |
| 8 | CloudShell에서 비공개 저장소 `git clone` 실패 | 공통 |
| 9 | 방금 만든 스크립트가 CloudShell에 없음 (`No such file`) | 공통 |
| 10 | `check-keep.sh`가 CloudFront 비밀 헤더를 실패로 표시 | 점검 |
| 11 | `dig: command not found` | 공통 |
| 12 | `tmp-apply.sh`를 Ctrl+C로 멈춘 뒤 확인 명령이 모두 실패 | 4 |
| 13 | ALB 직접 접속이 응답 없이 끝남(종료 코드 28) | 5 (정상) |
| 14 | (예상) NetworkPolicy를 켠 뒤 파드가 Ready가 안 됨 / ALB 대상 unhealthy | 켜기 |
| 15 | Ingress `ADDRESS`가 비어 있고 LBC 로그에 `certificate signed by unknown authority` | 켜기(argocd) |
| 16 | ArgoCD 화면에서 로그인하면 아무 반응 없이 로그인 화면으로 돌아옴 | 화면(port-forward) |
| 17 | argocd 단계 helm 설치가 `User ".../user/lab" cannot get resource ... is forbidden` | 켜기(argocd) |

---

## 1. 파드 `CreateContainerConfigError`
- **증상**: `kubectl -n app-bird-3 get pods` → `0/1 CreateContainerConfigError`. 이벤트에 `container has runAsNonRoot and image has non-numeric user (nonroot), cannot verify user is non-root`.
- **원인**: 파드에 `runAsNonRoot: true`를 걸었는데 distroless 이미지의 USER가 숫자가 아닌 이름(`nonroot`). kubelet이 root 여부를 판단하지 못해 실행을 막는다.
- **확인**: `kubectl -n app-bird-3 describe pod | tail -30`
- **해결**: `cluster/apps/lab/base/03-deployment.yaml` 파드 `securityContext`에 `runAsUser: 65532`, `runAsGroup: 65532`(distroless nonroot의 번호). 보안 수준은 같다. (2026-12-04, 커밋 c048196)
- **새 앱**: `add-app.sh`로 만든 매니페스트도 같은 값을 쓴다.

## 2. CloudFront `502` / "Failed to contact the origin"
- **증상**: `curl -s https://lab.nc2030.com/api/health` → HTML 오류 페이지 "Failed to contact the origin", 또는 상태 코드 `502`.
- **원인 후보**(위에서부터 확인):
  1. Route 53에 `origin-lab` A 레코드가 없음 → 3번.
  2. ALB에 443 리스너·인증서가 없음.
  3. ALB 보안 그룹이 CloudFront 접두사 목록(`pl-22a6434b`)을 허용하지 않음.
- **확인**:
  ```bash
  aws route53 list-resource-record-sets --hosted-zone-id <HOSTED_ZONE_ID> --query "ResourceRecordSets[?contains(Name,'origin-lab')].[Name,Type]" --output text
  L=$(aws elbv2 describe-load-balancers --region ap-northeast-2 --query "LoadBalancers[?DNSName=='$(kubectl -n app-bird-3 get ingress api -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')'].LoadBalancerArn" --output text); aws elbv2 describe-listeners --region ap-northeast-2 --load-balancer-arn $L --query 'Listeners[].[Port,Protocol,length(Certificates||`[]`)]' --output text
  ```
  정상: `origin-lab.nc2030.com. A`(+ TXT) / `443 HTTPS 1`.
- 2026-12-04 원인은 1번(레코드 없음)이었다.

## 3. external-dns가 레코드를 안 만듦
- **증상**: 로그에 `Applying provider record filter for domains: []`, `All records are already up to date`. Route 53에 A 레코드 없음. `AccessDenied`는 없음.
- **원인**: `domainFilters: [origin-lab.nc2030.com]`이 영역 이름 `nc2030.com`보다 좁다. external-dns 0.24는 상위 영역을 기본으로 허용하지 않는다(`AWSZoneMatchParent:false`) → 대상 영역 0개.
- **확인**: `kubectl -n external-dns logs deploy/external-dns --tail=30`
- **해결**: `cluster/platform/external-dns/values.yaml` `extraArgs`에 `--aws-zone-match-parent`, `--zone-id-filter=<HOSTED_ZONE_ID>`. 이름 범위(`origin-lab`만)와 TXT 소유 표시는 그대로라 상용 레코드는 안전. (2026-12-04, 커밋 db6365c)
- **이후(2026-12-05)**: 앱마다 이름을 적는 `domainFilters`를 없앴다(앱이 늘어도 고칠 것 없게). 보호는 TXT 소유 표시 + 영역 ID 제한 + `origin-` 이름 규칙.
- **반영 앞당기기**: `kubectl -n argocd annotate application platform-external-dns argocd.argoproj.io/refresh=hard --overwrite`
- **정상 로그**: `Desired change: CREATE origin-lab.nc2030.com A`

## 4. `--dry-run=server`가 네임스페이스 없음으로 실패
- **증상**: `namespace/app-bird-3 created (server dry run)` 뒤에 `namespaces "app-bird-3" not found` 여러 줄.
- **원인**: 서버 검사는 네임스페이스를 실제로 만들지 않아 그 안의 자원 검사가 실패한다. 매니페스트 오류가 아니다.
- **해결**: 이 단계는 건너뛴다(문법은 매니페스트 CI가 검사). 네임스페이스가 이미 있으면 통과한다.

## 5. `kubectl get nodes`가 `No resources found`
- **증상**: 노드그룹 생성 직후 노드가 안 보이고 `aws-node` 등이 `Init`.
- **원인**: 노드가 합류하는 중. 1~2분이면 `Ready`.
- **5분 넘게 `Init`이면**: `kubectl describe pod -n kube-system -l k8s-app=aws-node | tail -20`

## 6. `kubectl scale`로 바꾼 파드 수가 되돌아감
- **원인**: ArgoCD `selfHeal: true`가 Git 값(`replicas`)으로 되돌린다. Ingress를 `kubectl delete`로 지워도 되살아난다.
- **해결**: Git(`03-deployment.yaml`)을 고쳐 main에 병합한다. 끌 때는 `kubectl -n argocd delete applicationset apps`(runbook 4-4 F).

## 7. CloudShell `git pull`이 "divergent branches"
- **원인**: `--depth 1` 얕은 복사본이라 이어 붙이지 못한다.
- **해결**(이 복사본은 고치지 않으므로 원격으로 맞춘다):
  ```bash
  cd ~/claude01 && git fetch -q --depth 1 origin main && git checkout -q -B main FETCH_HEAD
  ```

## 8. CloudShell에서 비공개 저장소 clone 실패
- **해결**: `gh` 브라우저 로그인(runbook 4-3 0번). `~/bin/gh auth login --hostname github.com --git-protocol https --web` → 코드 입력 → `~/bin/gh auth setup-git`.

## 9. 스크립트가 CloudShell에 없음 (`No such file or directory`)
- **원인**: 작업 브랜치에만 있고 main에 병합하지 않았다.
- **해결**: main 병합 후 7번 명령, 또는 브랜치 시험: `git fetch -q --depth 1 origin claude/epic-allen-y9bsre && git checkout -q FETCH_HEAD`

## 10. `check-keep.sh`가 CloudFront 비밀 헤더를 실패로 표시
- **원인(2026-12-04)**: 스크립트 조회식 오류였다(설정은 정상). 커밋 8c906d0에서 수정.
- **값을 노출하지 않고 확인**:
  ```bash
  D=$(aws cloudfront list-distributions --query "DistributionList.Items[?Aliases.Items[0]=='lab.nc2030.com'].Id" --output text)
  S=$(aws ssm get-parameter --name /app-bird-3/origin-verify --with-decryption --query Parameter.Value --output text); H=$(aws cloudfront get-distribution-config --id $D --query "DistributionConfig.Origins.Items[?DomainName=='origin-lab.nc2030.com'] | [0].CustomHeaders.Items[?HeaderName=='X-Origin-Verify'] | [0].HeaderValue" --output text); echo "SSM ${#S}자 / CloudFront ${#H}자 / 같음: $([ "$S" = "$H" ] && echo 예 || echo 아니오)"; unset S H
  ```
- **값이 정말 다르면**: runbook 4-6 D-3(값 바꾸기).

## 11. `dig: command not found`
- CloudShell에는 없다. Route 53을 직접 본다(2번의 첫 명령).

## 12. `tmp-apply.sh`를 Ctrl+C로 멈춘 뒤 확인이 모두 실패
- **원인**: 롤아웃 대기를 끊으면 파드가 아직 준비 전이라 port-forward·조회가 실패한다. 실제 원인(1번 등)은 `describe`로 본다.
- **해결**: 끝까지 기다린다(최대 3분). 파드 라벨은 `app=api`.

## 13. ALB 직접 접속이 응답 없이 끝남(종료 코드 28)
- **정상**이다(lab-D027). 보안 그룹이 CloudFront 접두사 목록만 허용해 시간 초과가 난다. 응답이 오면(404 포함) 차단이 깨진 것 → 보안 그룹 규칙 확인(2번 원인 3).

## 14. (예상, 아직 실측 전) NetworkPolicy를 켠 뒤 파드 Ready 안 됨 / ALB 대상 unhealthy
- **배경(2026-12-05)**: 앱마다 `base/05-networkpolicy.yaml`(자동 생성)이 들어오는 연결을 같은 앱·ALB 전용 서브넷(`settings.yaml` `network.albSubnetCidr*`)·`allowFrom`만 허용한다.
- **확인**: `kubectl -n <ns> describe pod | tail -20`(probe 실패?), `kubectl -n <ns> get networkpolicy`, 대상 그룹 상태.
- **원인 후보**: ① ALB가 아직 옛 서브넷에 있음(ALB 전용 서브넷 태그가 반영되기 전 생성) ② kubelet 상태 확인이 막힘 ③ vpc-cni 네트워크 정책 기능 꺼짐.
- **임시 해결**: `settings.yaml` `cluster.networkPolicy: false` → `up.sh --only cluster`(정책 객체는 있어도 적용 안 됨). 원인을 찾은 뒤 다시 켠다.

## 15. Ingress `ADDRESS`가 비어 있음, LBC 로그 `certificate signed by unknown authority`
- **증상(2026-12-05 실측)**: lab 앱이 `Synced/Progressing`에서 멈춤, `kubectl get ingress -A`의 ADDRESS가 빔. `kubectl -n kube-system logs deploy/aws-load-balancer-controller`에 `failed calling webhook "vingress.elbv2.k8s.aws" ... x509: certificate signed by unknown authority`.
- **원인**: LBC 차트는 렌더할 때마다 웹훅용 자체 CA를 새로 만든다. ArgoCD가 처음 배포 중 다시 시도하면 비밀 `aws-load-balancer-tls`(서버 인증서)와 웹훅 설정의 `caBundle`(믿을 CA)이 서로 다른 회차가 된다. 두 값은 ArgoCD 비교에서 빼 두어(`appset-platform.yaml` ignoreDifferences) 스스로 바로잡지 않는다.
- **자동 처리**: `install.sh`가 platform 등록 직후 두 값을 비교해 다르면 맞추고 컨트롤러를 다시 시작한다.
- **손으로 할 때**:
  ```bash
  CA=$(kubectl -n kube-system get secret aws-load-balancer-tls -o jsonpath='{.data.ca\.crt}'); for n in $(kubectl get validatingwebhookconfiguration,mutatingwebhookconfiguration -o name | grep aws-load-balancer); do kubectl get $n -o json | jq --arg ca "$CA" '.webhooks[].clientConfig.caBundle=$ca' | kubectl replace -f -; done
  kubectl -n kube-system rollout restart deploy/aws-load-balancer-controller
  ```
  1~3분 뒤 `kubectl get ingress -A`에 ADDRESS가 나온다.
- 시작 직후 잠깐 나오는 `no endpoints available for service "aws-load-balancer-webhook-service"`는 컨트롤러가 뜨기 전이라 정상.

## 16. ArgoCD 로그인 후 아무 반응 없이 로그인 화면으로 돌아옴
- **증상(2026-12-06 실측)**: PC port-forward(`http://localhost:8080`)로 화면은 열리고 비밀번호도 맞는데 로그인 화면으로 돌아온다. 서버 로그에 `Invalid username or password`는 없고 `no session information`만.
- **원인**: Safari는 `http://localhost`에서 ArgoCD 로그인 쿠키(Secure 표시)를 버린다. Chrome·Firefox는 localhost를 보안 연결로 취급해 받아 준다.
- **해결**: Chrome 또는 Firefox로 연다. 그래도 안 되면 시크릿 창(예전 `localhost:8080` 쿠키), 쿠키 차단 확장 끄기.
- 비밀번호를 Mac 터미널에서 볼 때 끝에 붙는 `%`를 같이 복사하지 않는다(명령 끝에 `; echo`).

## 17. argocd 단계에서 `user/lab ... is forbidden`
- **증상(2026-12-06 실측)**: 클러스터를 막 만든 직후(노드 81초) `helm upgrade --install argocd`가 `User ".../user/lab" cannot get resource "networkpolicies" ... is forbidden`으로 멈춤. 같은 설정으로 12-05 두 번은 문제없었다.
- **원인(추정)**: 사용자 `lab`의 클러스터 관리자 권한(cluster 스택 `OperatorAccess`, AmazonEKSClusterAdminPolicy)이 만들어진 직후 아직 반영되지 않았다.
- **자동 처리**: `install.sh`가 설치 전에 `kubectl auth can-i '*' '*' --all-namespaces`가 `yes`가 될 때까지 최대 3분 기다린다. 3분이 지나도 `no`면 권한 문제로 보고 멈춘다.
- **손으로**: 1~2분 뒤 `up.sh --from argocd`. 계속이면 `aws sts get-caller-identity`(지금 사용자), `aws eks list-access-entries --cluster-name app-bird-3`.

