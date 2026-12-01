#!/usr/bin/env bash
set -Eeuo pipefail
INSTALL_DIR="${1:-/opt/ppanel}"
BASE_URL="https://raw.githubusercontent.com/cnmay1032-tech/PPanel-Stable-Installer/main"
die(){ echo "错误：$*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "请使用 root 运行"
. /etc/os-release
[[ "${ID:-}" == debian && ( "${VERSION_ID%%.*}" == 12 || "${VERSION_ID%%.*}" == 13 ) ]] || die "仅支持 Debian 12 / Debian 13"
[[ "$(uname -m)" == x86_64 || "$(uname -m)" == aarch64 ]] || die "当前架构仅支持 amd64 / arm64"

echo "========== PPanel 完整面板安装 =========="
echo "后端版本："
echo "1) LTS（官方固定稳定通道，默认）"
echo "2) Latest（最新正式版）"
echo "3) Beta（测试版，不建议生产）"
echo "4) Nightly（每日开发构建，不建议生产）"
echo "5) 自定义后端标签"
read -r -p "请选择后端通道 [1]: " choice
case "${choice:-1}" in
  1) SERVER_TAG=lts ;;
  2) SERVER_TAG=latest ;;
  3) SERVER_TAG=beta ;;
  4) SERVER_TAG=nightly ;;
  5) read -r -p "输入后端镜像标签: " SERVER_TAG; [[ "$SERVER_TAG" =~ ^[A-Za-z0-9._-]+$ ]] || die "标签格式无效" ;;
  *) die "无效选项" ;;
esac

echo
echo "前端使用官方 frontend Release 的静态构建包（管理端 + 用户端）"
read -r -p "前端版本 [v1.24.0]: " FRONTEND_VERSION
FRONTEND_VERSION="${FRONTEND_VERSION:-v1.24.0}"
[[ "$FRONTEND_VERSION" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+([.-][A-Za-z0-9.-]+)?$ ]] || die "前端版本格式无效"
FRONTEND_VERSION="${FRONTEND_VERSION#v}"
FRONTEND_VERSION="v$FRONTEND_VERSION"

echo
read -r -p "主域名（例如 example.com，需已解析到本服务器）: " DOMAIN
[[ "$DOMAIN" =~ ^[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || die "域名格式无效"
ADMIN_DOMAIN="admin.$DOMAIN"
USER_DOMAIN="user.$DOMAIN"
API_DOMAIN="api.$DOMAIN"
echo "管理端：https://$ADMIN_DOMAIN"
echo "用户端：https://$USER_DOMAIN"
echo "API：https://$API_DOMAIN"
read -r -p "确认开始安装？[y/N] " confirm
[[ "$confirm" =~ ^[Yy]$ ]] || exit 0

command -v curl >/dev/null || { apt-get update; apt-get install -y curl ca-certificates; }
command -v openssl >/dev/null || { apt-get update; apt-get install -y openssl; }
command -v tar >/dev/null || { apt-get update; apt-get install -y tar; }
command -v docker >/dev/null || { apt-get update; apt-get install -y ca-certificates curl; curl -fsSL https://get.docker.com | sh; }
docker compose version >/dev/null 2>&1 || die "需要 Docker Compose v2"
command -v getent >/dev/null || die "缺少 getent 命令"
for host in "admin.$DOMAIN" "user.$DOMAIN" "api.$DOMAIN"; do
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
mkdir -p "$INSTALL_DIR"/{etc,web/admin,web/user}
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
curl -fL --retry 3 --retry-delay 2 "https://github.com/perfect-panel/frontend/releases/download/$FRONTEND_VERSION/ppanel-admin-web.tar.gz" -o "$TMP_DIR/admin.tar.gz" || die "无法下载官方管理端 $FRONTEND_VERSION 发布包"
curl -fL --retry 3 --retry-delay 2 "https://github.com/perfect-panel/frontend/releases/download/$FRONTEND_VERSION/ppanel-user-web.tar.gz" -o "$TMP_DIR/user.tar.gz" || die "无法下载官方用户端 $FRONTEND_VERSION 发布包"
tar -tzf "$TMP_DIR/admin.tar.gz" >/dev/null || die "管理端发布包损坏"
tar -tzf "$TMP_DIR/user.tar.gz" >/dev/null || die "用户端发布包损坏"
tar -xzf "$TMP_DIR/admin.tar.gz" -C web/admin
tar -xzf "$TMP_DIR/user.tar.gz" -C web/user
[[ -s web/admin/index.html && -s web/user/index.html ]] || die "前端发布包缺少 index.html，停止部署"


touch etc/ppanel.yaml
chown 65532:65532 etc/ppanel.yaml
chmod 600 etc/ppanel.yaml
cat > Caddyfile <<EOF
$ADMIN_DOMAIN {
  encode zstd gzip
  handle /v1/* {
    reverse_proxy ppanel:8080
  }
  handle /v2/* {
    reverse_proxy ppanel:8080
  }
  handle {
    root * /srv/ppanel/web/admin
    try_files {path} /index.html
    file_server
  }
}
$USER_DOMAIN {
  encode zstd gzip
  handle /v1/* {
    reverse_proxy ppanel:8080
  }
  handle /v2/* {
    reverse_proxy ppanel:8080
  }
  handle {
    root * /srv/ppanel/web/user
    try_files {path} /index.html
    file_server
  }
}
$API_DOMAIN {
  encode zstd gzip
  reverse_proxy ppanel:8080
}
EOF
docker compose pull
docker compose up -d
echo "等待后端就绪..."
ready=0
for i in $(seq 1 60); do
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
