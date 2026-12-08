# 플랫폼 부품 (ApplicationSet `platform`)

부품마다 폴더 하나: `component.yaml`(name, namespace, chart, repoURL, version) + `values.yaml`.
`component.yaml`에 `manifests: true`가 있으면 같은 폴더의 `manifests/`(일반 매니페스트)도 같은 Application으로 배포한다. 노드마다 도는 부품은 `allNodes: true`(관리 노드 `nodeSelector` 검사에서 뺌, lab-D032).
폴더를 추가하면 ArgoCD가 Application `platform-<부품>`을 만들고, 지우면 지운다.
| 부품 | 차트(고정) | 네임스페이스 | 하는 일 | 파드 역할 |
|---|---|---|---|---|
| `aws-load-balancer-controller` | eks-charts 3.7.1 | kube-system | Ingress → ALB(그룹 `app-bird-3` 하나를 모든 앱이 공유) | `app-bird-3-lbc` |
| `external-dns` | external-dns 1.24.0 | external-dns | Ingress host → Route 53 레코드(sync, TXT 소유 `app-bird-3`, 범위 `origin-lab.nc2030.com`) | `app-bird-3-external-dns` |
| `kube-prometheus-stack` | prometheus-community 94.5.0 | monitoring | Prometheus(메트릭, emptyDir 2일)·Grafana·kube-state-metrics·node-exporter. 알림 끔. 화면은 port-forward `svc/kube-prometheus-stack-grafana` | 없음(AWS 권한 불필요) |
| `loki` | grafana 7.7.0 | monitoring | 로그 저장·조회. SingleBinary 1개(관리 노드), WAL은 노드 디스크 `/var/lib/loki`(hostPath), 저장은 S3 `app-bird-3-loki-…`(base), 보관 7일(수명 주기 14일), 조각을 5~15분마다 S3에 올림. 캐시·gateway·canary 끔 | `app-bird-3-loki`(cluster 스택 LokiIdentity) |
| `alloy` | grafana 1.16.0 | monitoring | **노드마다(DaemonSet)** 자기 노드 파드 로그 파일(`/var/log/pods`, 모든 네임스페이스) → Loki | 없음 |
| `aws-node-termination-handler` | eks-charts 0.21.0 | kube-system | 스팟 2분 중단 예고·정기 점검 예고를 노드마다 감지 → 그 노드 drain(IMDS 방식 DaemonSet, hostNetwork). 재조정 권고는 노드 그룹이 처리하므로 끔. 8단계 Karpenter 때 교체 | 없음 |
| `alloy-events` | grafana 1.16.0(alloy 차트) | monitoring | 쿠버네티스 이벤트 → Loki. Deployment 1개(관리 노드, 중복 방지) | 없음 |
| `keda` | kedacore 2.21.1 | keda | 기준을 보고 HPA를 만들어 앱 파드 수 조정(lab: CPU 100%·60초, 최소 2·최대 6). operator·metrics apiserver·webhook 각 1개(관리 노드) | 없음(CPU 기준은 AWS 권한 불필요) |
| `metrics-server` | metrics-server 3.14.0 | kube-system | 파드·노드의 지금 CPU·메모리 → `kubectl top`, HPA·KEDA cpu 기준. 1개(관리 노드), 저장 안 함 | 없음 |
| `karpenter` | public.ecr.aws(OCI) 1.15.4 | karpenter | 대기(Pending) 앱 파드를 보고 앱 노드(스팟)를 더 띄우고, 비거나 덜 쓰이면 5분 뒤 정리(파드를 노드그룹 등 남는 자리로 옮기고 지움, WhenEmptyOrUnderutilized). 규칙 `manifests/nodepool.yaml`은 `config.py gen`이 `settings.yaml` `cluster.karpenter`에서 만듦(상한 CPU 4). 컨트롤러 1개(관리 노드). SQS 안 씀(중단 예고는 termination-handler) | `app-bird-3-karpenter` |

나중: 메트릭 S3 보관(Thanos), Tempo(`infra/infrastructure.md` 6장).
값에 AWS ID를 적지 않는다: LB Controller는 VPC를 이름 태그(`Name=app-bird-3`)로 찾는다.
