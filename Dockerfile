FROM debian:bookworm-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates tzdata \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /app/etc /app/logs /app/cache \
    && chown -R 65532:65532 /app

COPY --chown=65532:65532 backend/ppanel-server /app/ppanel
COPY --chown=65532:65532 backend/etc/ /app/etc/

WORKDIR /app
ENV TZ=Asia/Shanghai
USER 65532:65532
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 CMD ["/app/ppanel", "healthcheck"]
ENTRYPOINT ["/app/ppanel"]
CMD ["run", "--config", "etc/ppanel.yaml"]
