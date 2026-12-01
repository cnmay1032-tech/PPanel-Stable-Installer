FROM golang:1.27.4-bookworm AS backend-builder

ARG BACKEND_VERSION=v2.1.0
ENV CGO_ENABLED=0

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl python3 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src
RUN curl -fL --retry 3 --retry-delay 2 \
      "https://github.com/perfect-panel/backend/archive/refs/tags/${BACKEND_VERSION}.tar.gz" \
      -o /tmp/backend.tar.gz \
    && tar -xzf /tmp/backend.tar.gz --strip-components=1 \
    && rm /tmp/backend.tar.gz

COPY patches/patch-backend-v2.1.0-email-audit.py /tmp/patch-backend.py
RUN python3 /tmp/patch-backend.py \
    && gofmt -w internal/module/platform/entity/log/log.go internal/module/platform/entity/log/log_test.go internal/module/platform/entity/log/encoding_test.go internal/transport/task/email/send_email.go internal/transport/task/email/send_email_test.go \
    && go test ./internal/module/platform/entity/log ./internal/transport/task/email \
    && mkdir -p /out/etc /out/logs /out/cache \
    && cp -a etc/. /out/etc/ \
    && VERSION=2.1.0 CHANNEL=stable go build -trimpath -ldflags="$(VERSION=2.1.0 CHANNEL=stable sh script/ldflags.sh)" -o /out/ppanel-server main.go

FROM debian:bookworm-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates tzdata \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /app/etc /app/logs /app/cache \
    && chown -R 65532:65532 /app

COPY --from=backend-builder /out/ppanel-server /app/ppanel
COPY --from=backend-builder --chown=65532:65532 /out/etc/ /app/etc/

WORKDIR /app
ENV TZ=Asia/Shanghai
USER 65532:65532
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 CMD ["/app/ppanel", "healthcheck"]
ENTRYPOINT ["/app/ppanel"]
CMD ["run", "--config", "etc/ppanel.yaml"]
