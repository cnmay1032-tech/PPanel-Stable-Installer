#!/usr/bin/env bash
set -Eeuo pipefail
INSTALL_DIR="${1:-/opt/ppanel}"
BASE_URL="https://raw.githubusercontent.com/cnmay1032-tech/PPanel-Stable-Installer/main"
die(){ echo "错误：$*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "请使用 root 运行"
. /etc/os-release
[[ "${ID:-}" == debian && ( "${VERSION_ID%%.*}" == 12 || "${VERSION_ID%%.*}" == 13 ) ]] || die "仅支持 Debian 12 / Debian 13"
[[ "$(uname -m)" == x86_64 || "$(uname -m)" == aarch64 ]] || die "当前架构仅支持 amd64 / arm64"

echo "========== PPanel 稳定版安装候选 =========="
SERVER_TAG=1.21.7
FRONTEND_VERSION=v1.24.0
ADMIN_SHA256=be51d988e65354faae6ec2e80c2c7232626289f12f5fc9b19d5b694d43930094
USER_SHA256=63ce0ff391b664c8213aca48674fbb41ef0c17f2e3a26a39f6e63bce46ce9810
echo "后端固定版本：$SERVER_TAG（官方 README 说明 LTS 标签目前固定在此版本）"
echo "前端固定版本：$FRONTEND_VERSION（校验官方 Release SHA-256）"
echo "不使用 latest、beta、nightly 或滚动标签。"

echo
# 用户指定的三个独立站点域名：管理端、API、用户登录面板
ADMIN_DOMAIN="admin.258158.xyz"
API_DOMAIN="api.258158.xyz"
USER_DOMAIN="jokercloud.258158.xyz"
echo "管理端：https://$ADMIN_DOMAIN"
echo "API：https://$API_DOMAIN"
echo "用户登录面板：https://$USER_DOMAIN"
read -r -p "确认开始安装？[y/N] " confirm
[[ "$confirm" =~ ^[Yy]$ ]] || exit 0

command -v curl >/dev/null || { apt-get update; apt-get install -y curl ca-certificates; }
command -v openssl >/dev/null || { apt-get update; apt-get install -y openssl; }
command -v tar >/dev/null || { apt-get update; apt-get install -y tar; }
command -v sha256sum >/dev/null || { apt-get update; apt-get install -y coreutils; }
if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
  apt-get update
  apt-get install -y ca-certificates curl
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  cat > /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: ${VERSION_CODENAME}
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
  apt-get update
  # Do not remove conflicting runtimes automatically; that could disrupt existing workloads.
  for pkg in docker.io docker-compose docker-doc podman-docker containerd runc; do
    if dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null | grep -qx installed; then
      die "检测到冲突软件包 $pkg。为避免影响现有容器，请先在新服务器确认并移除冲突包后重试"
    fi
  done
  DEBIAN_FRONTEND=noninteractive apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi
systemctl enable --now docker
docker info >/dev/null 2>&1 || die "Docker daemon 未正常运行"
docker compose version >/dev/null 2>&1 || die "需要 Docker Compose v2"
command -v getent >/dev/null || die "缺少 getent 命令"
for host in "$ADMIN_DOMAIN" "$USER_DOMAIN" "$API_DOMAIN"; do
  getent ahosts "$host" >/dev/null || die "$host 尚未解析，请先设置 DNS A/AAAA 记录"
done
if command -v ss >/dev/null 2>&1; then
  for port in 80 443; do
    if ss -ltnH "sport = :$port" | grep -q .; then die "端口 $port 已被占用，请先释放该端口"; fi
  done
fi
if [[ -e "$INSTALL_DIR/compose.yaml" || -e "$INSTALL_DIR/.env" ]]; then die "$INSTALL_DIR 已存在部署文件；为防覆盖停止安装"; fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
mkdir -p "$INSTALL_DIR"/{etc,web/admin,web/user,scripts}\nchmod 755 "$INSTALL_DIR" "$INSTALL_DIR/web" "$INSTALL_DIR/web/admin" "$INSTALL_DIR/web/user"\nchmod 700 "$INSTALL_DIR/etc" "$INSTALL_DIR/scripts"
cd "$INSTALL_DIR"
DB_PASSWORD="$(openssl rand -hex 24)"
REDIS_PASSWORD="$(openssl rand -hex 24)"
cat > .env <<EOF
POSTGRES_PASSWORD=$DB_PASSWORD
REDIS_PASSWORD=$REDIS_PASSWORD
PPANEL_DB=postgres://ppanel:$DB_PASSWORD@postgres:5432/ppanel?sslmode=disable
PPANEL_REDIS=redis://:$REDIS_PASSWORD@redis:6379/0
PPANEL_SERVER_TAG=$SERVER_TAG
EOF
chmod 600 .env

curl -fsSL "$BASE_URL/compose.yaml" -o compose.yaml
curl -fsSL "$BASE_URL/Caddyfile" -o Caddyfile
curl -fsSL "$BASE_URL/scripts/backup.sh" -o scripts/backup.sh
curl -fsSL "$BASE_URL/scripts/restore.sh" -o scripts/restore.sh
chmod 700 scripts/backup.sh scripts/restore.sh\nchmod 600 .env
curl -fL --retry 3 --retry-delay 2 "https://github.com/perfect-panel/frontend/releases/download/$FRONTEND_VERSION/ppanel-admin-web-with-api.tar.gz" -o "$TMP_DIR/admin.tar.gz" || die "无法下载官方管理端 $FRONTEND_VERSION 发布包"
curl -fL --retry 3 --retry-delay 2 "https://github.com/perfect-panel/frontend/releases/download/$FRONTEND_VERSION/ppanel-user-web-with-api.tar.gz" -o "$TMP_DIR/user.tar.gz" || die "无法下载官方用户端 $FRONTEND_VERSION 发布包"
printf '%s  %s\n' "$ADMIN_SHA256" "$TMP_DIR/admin.tar.gz" | sha256sum -c - || die "管理端发布包 SHA-256 校验失败"
printf '%s  %s\n' "$USER_SHA256" "$TMP_DIR/user.tar.gz" | sha256sum -c - || die "用户端发布包 SHA-256 校验失败"
for archive in "$TMP_DIR/admin.tar.gz" "$TMP_DIR/user.tar.gz"; do
  tar -tzf "$archive" >/dev/null || die "前端发布包损坏：$archive"
  if tar -tzf "$archive" | awk 'BEGIN{bad=0} /^\\//{bad=1} {n=split($0,a,"/"); for(i=1;i<=n;i++) if(a[i]=="..") bad=1} END{exit bad?0:1}'; then
    die "前端发布包包含不安全路径，拒绝解压"
  fi
done
tar -xzf "$TMP_DIR/admin.tar.gz" -C web/admin
tar -xzf "$TMP_DIR/user.tar.gz" -C web/user
[[ -s web/admin/index.html && -s web/user/index.html ]] || die "前端发布包缺少 index.html，停止部署"

touch etc/ppanel.yaml
chown 65532:65532 etc/ppanel.yaml
chmod 600 etc/ppanel.yaml
cat > Caddyfile <<EOF
$ADMIN_DOMAIN {
  encode zstd gzip
  handle_path /api/* {
    reverse_proxy ppanel:8080
  }
  handle /v1/* {
    reverse_proxy ppanel:8080
  }
  handle /v2/* {
    reverse_proxy ppanel:8080
  }
  handle {
    root * /srv/ppanel/admin
    try_files {path} /index.html
    file_server
  }
}
$USER_DOMAIN {
  encode zstd gzip
  handle_path /api/* {
    reverse_proxy ppanel:8080
  }
  handle /v1/* {
    reverse_proxy ppanel:8080
  }
  handle /v2/* {
    reverse_proxy ppanel:8080
  }
  handle {
    root * /srv/ppanel/user
    try_files {path} /index.html
    file_server
  }
}
$API_DOMAIN {
  encode zstd gzip
  handle_path /api/* {
    reverse_proxy ppanel:8080
  }
  handle {
    reverse_proxy ppanel:8080
  }
}
EOF

docker compose config --quiet || die "Compose 配置校验失败"
docker compose pull
docker compose up -d
echo "等待后端就绪..."
ready=0
for _ in {1..60}; do
  if curl -fsS http://127.0.0.1:8080/readyz >/dev/null 2>&1; then ready=1; break; fi
  sleep 5
done
docker compose ps
[[ "$ready" -eq 1 ]] || { echo "后端未就绪，请查看 docker compose logs --tail=150 ppanel"; exit 1; }
echo
echo "PPanel 服务已启动。"
echo "管理端：https://$ADMIN_DOMAIN"
echo "用户端：https://$USER_DOMAIN"
echo "API：https://$API_DOMAIN"
echo "首次管理员账号密码请查看：docker logs ppanel-server"
echo "部署目录：$INSTALL_DIR"
echo "首次登录后请立即修改管理员密码。"
