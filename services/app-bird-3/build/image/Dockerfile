# app-bird-2 앱의 파드용 이미지 (EKS, docs/services/app-bird-3/infra/infrastructure.md 4장)
# 실행 파일은 services/app-bird-2/pod(파드 전용 작업공간). 앱 기능은 backend/api 라이브러리를 그대로 쓰고
# 동시 실행 제한·정상 종료·멈춘 작업 정리·/api/health를 더한다. 상용 Lambda(backend/api 실행 파일)와 상관없다.
#
# 앱 소스(빌드 컨텍스트)는 services/app-bird-2, 이 파일은 포장 방법만. ignore는 옆의 Dockerfile.dockerignore
# 빌드(저장소 루트에서):  docker buildx build --platform linux/arm64 -f services/app-bird-3/build/image/Dockerfile -t app-bird-2-api services/app-bird-2
# 실행:  docker run -p 8080:8080 -e AWS_REGION=ap-northeast-2 app-bird-2-api
#   - 설정: 이미지 안 /app/settings.json(config/settings로 만든 기본값). 다른 값은 파일을 마운트하고 SETTINGS_PATH로 지정
#   - 파드 설정: POD_MAX_SYNC(동기 계산 동시, 기본 1), POD_MAX_JOBS(비동기 동시, 기본 1), POD_MAX_QUEUE(비동기 대기, 기본 3), POD_DRAIN_SECONDS(종료 때 기다림, 기본 job.maxSeconds+20)
#
# 빌드 단계는 빌드하는 컴퓨터의 아키텍처에서 돌고(BUILDPLATFORM), 대상 아키텍처(TARGETARCH)로 교차 컴파일한다.
# QEMU로 컴파일하지 않으므로 x86 컴퓨터에서 arm64 이미지를 만들어도 빠르다.

# 버전 고정: 기반 이미지는 태그 + 다이제스트(태그가 다시 올라와도 같은 이미지), apt 패키지는 버전 명시.
# Rust 버전은 pod/rust-toolchain.toml(backend와 같게), 크레이트는 pod/Cargo.lock(--locked)이 고정한다.
# 올릴 때: 새 다이제스트를 확인해 바꾸고 이미지를 다시 빌드·시험한다(docs/services/app-bird-3/infra/infrastructure.md 4장).
FROM --platform=$BUILDPLATFORM rust:1.97.0-bookworm@sha256:8fa55b2f3ddf97471ab6a767bfa3f37e6bad0986ba823e75fea57e2a2a5c3073 AS base
ARG BUILDARCH
ARG TARGETARCH
ARG GCC_CROSS_VERSION=4:12.2.0-3
ARG LIBC_CROSS_VERSION=2.36-8cross1
# 대상이 빌드 컴퓨터와 다를 때만 교차 컴파일러를 설치한다(같으면 기본 gcc로 충분).
RUN set -eu; \
    case "$BUILDARCH/$TARGETARCH" in \
      amd64/arm64) pkgs="gcc-aarch64-linux-gnu=$GCC_CROSS_VERSION libc6-dev-arm64-cross=$LIBC_CROSS_VERSION" ;; \
      arm64/amd64) pkgs="gcc-x86-64-linux-gnu=$GCC_CROSS_VERSION libc6-dev-amd64-cross=$LIBC_CROSS_VERSION" ;; \
      *) pkgs="" ;; \
    esac; \
    if [ -n "$pkgs" ]; then apt-get update && apt-get install -y --no-install-recommends $pkgs && rm -rf /var/lib/apt/lists/*; fi
ENV CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER=aarch64-linux-gnu-gcc \
    CC_aarch64_unknown_linux_gnu=aarch64-linux-gnu-gcc \
    CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER=x86_64-linux-gnu-gcc \
    CC_x86_64_unknown_linux_gnu=x86_64-linux-gnu-gcc
WORKDIR /src

# --- 의존성 층 분리(cargo-chef와 같은 방식) ---
# plan: 소스 전체에서 Cargo.toml·Cargo.lock·rust-toolchain.toml만 뽑고 빈 소스(lib.rs, main.rs)를 만든다.
#   이 단계는 소스가 바뀌면 다시 돌지만, 결과(/skel)가 같으면 다음 deps 단계는 캐시를 그대로 쓴다.
FROM base AS plan
COPY backend/ backend/
COPY pod/ pod/
RUN set -eu; mkdir /skel; \
    for m in $(find backend pod -name Cargo.toml -not -path '*/target/*' | sort); do \
      d=$(dirname "$m"); mkdir -p "/skel/$d/src"; cp "$m" "/skel/$m"; \
      : > "/skel/$d/src/lib.rs"; echo 'fn main() {}' > "/skel/$d/src/main.rs"; \
    done; \
    for f in backend/Cargo.lock backend/rust-toolchain.toml pod/Cargo.lock pod/rust-toolchain.toml; do cp "$f" "/skel/$f"; done

# deps: 의존 크레이트만 빌드(빌드 시간 대부분). Cargo.lock·Cargo.toml이 같으면 캐시에서 바로 나온다.
FROM base AS deps
COPY --from=plan /skel/ /src/
RUN cd /src/backend && cargo build -q --release --locked -p tools
RUN case "$TARGETARCH" in arm64) T=aarch64-unknown-linux-gnu ;; amd64) T=x86_64-unknown-linux-gnu ;; *) echo "모르는 아키텍처 $TARGETARCH"; exit 1 ;; esac \
 && cd /src/pod && cargo build -q --release --locked --target "$T"

# build: 빈 소스를 실제 소스로 바꾸고 우리 크레이트(prime-core, common, api, tools, pod)만 다시 빌드한다.
FROM deps AS build
ARG COMMIT=local
RUN rm -rf /src/backend/*/src /src/pod/src
COPY backend/ backend/
COPY config/ config/
COPY service.yaml ./
COPY pod/ pod/
# 복사한 파일의 수정 시각이 빈 소스 빌드보다 이를 수 있어, cargo가 다시 빌드하도록 시각을 새로 한다.
RUN find /src/backend /src/pod -name '*.rs' -not -path '*/target/*' -exec touch {} +
WORKDIR /src/backend
RUN case "$TARGETARCH" in arm64) T=aarch64-unknown-linux-gnu ;; amd64) T=x86_64-unknown-linux-gnu ;; *) echo "모르는 아키텍처 $TARGETARCH"; exit 1 ;; esac \
 && SERVICE_DIR=/src cargo run -q --release -p tools --bin settings -- check \
 && mkdir -p /out \
 && SERVICE_DIR=/src cargo run -q --release -p tools --bin settings -- build /out "$COMMIT" \
 && cd /src/pod \
 && cargo build --release --locked --target "$T" \
 && cp "target/$T/release/pod" /out/pod

FROM gcr.io/distroless/cc-debian12:nonroot@sha256:9dac0a79194e45a7da0158a9c6da57b217585af0786db3845d1f0ec1a0dd182f
ARG COMMIT=local
# 이미지만 보고 출처·커밋을 알 수 있게(OCI 표준 라벨). docker inspect, ECR 콘솔에서 보인다
LABEL org.opencontainers.image.title="app-bird-3 api (app-bird-2 앱)" \
      org.opencontainers.image.source="https://github.com/ncroud/claude01" \
      org.opencontainers.image.revision="$COMMIT"
WORKDIR /app
COPY --from=build /out/pod /app/pod
COPY --from=build /out/settings.json /app/settings.json
ENV SETTINGS_PATH=/app/settings.json \
    PORT=8080 \
    RUST_LOG=info
EXPOSE 8080
USER nonroot
ENTRYPOINT ["/app/pod"]
