#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

REPO="cnmay1032-tech/PPanel-Stable-Installer"
BASE_URL="https://raw.githubusercontent.com/${REPO}/main"
INSTALL_DIR="${PPANEL_INSTALL_DIR:-/opt/ppanel}"
BACKEND_VERSION="v2.1.0"
BACKEND_IMAGE="ppanel-server:2.1.0"
FRONTEND_VERSION="v1.25.1"
ADMIN_SHA256="abcff286901c14c6dd06e6c265e9a0800ed8c266310484338b3eb3c3bf782a70"
USER_SHA256="5fae1db55cb2d218e7a32da994a73b7b4dd5c50615a4415780bc7e9b3b2841b7"
BACKEND_AMD64_SHA256="c198ff98947f2ea3ef3e8516afd62758d34a4b6720d7da1a1916ca9cf4a37499"
BACKEND_ARM64_SHA256="1111b77f5e8d632846464c8f18d474b4dd6e4e055810441acefec00c90433422"
ADMIN_DOMAIN="admin.258158.xyz"
API_DOMAIN="api.258158.xyz"
USER_DOMAIN="jokercloud.258158.xyz"

die(){ echo "错误：$*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "请使用 root 运行"
[[ ! -e "$INSTALL_DIR/compose.yaml" && ! -e "$INSTALL_DIR/.env" ]] || die "$INSTALL_DIR 已存在部署文件，拒绝覆盖"
. /etc/os-release
[[ "${ID:-}" == debian && ( "${VERSION_ID%%.*}" == 12 || "${VERSION_ID%%.*}" == 13 ) ]] || die "仅支持 Debian 12 / 13"
case "$(dpkg --print-architecture)" in
  amd64) BACKEND_SHA256="$BACKEND_AMD64_SHA256" ;;
  arm64) BACKEND_SHA256="$BACKEND_ARM64_SHA256" ;;
  *) die "仅支持 amd64 / arm64" ;;
esac
ARCH="$(dpkg --print-architecture)"

echo "PPanel 后端官方二进制：$BACKEND_VERSION ($ARCH)"
echo "管理端/用户端：$FRONTEND_VERSION"
echo "管理端：https://$ADMIN_DOMAIN"
echo "API：https://$API_DOMAIN"
echo "用户端：https://$USER_DOMAIN"
echo "说明：官方 2.1.0 Docker Hub 标签尚未发布；本安装器使用官方 Release 二进制构建本机镜像，不使用旧版镜像。"
read -r -p "确认在全新服务器安装？输入 INSTALL： " answer
[[ "$answer" == INSTALL ]] || exit 0

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y ca-certificates curl openssl tar coreutils iproute2
if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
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
  for pkg in docker.io docker-compose docker-doc podman-docker containerd runc; do
    if dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null | grep -qx installed; then
      die "检测到冲突软件包 $pkg；请先确认并移除后重试"
    fi
  done
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi
systemctl enable --now docker
docker info >/dev/null 2>&1 || die "Docker 服务未正常运行"
docker compose version >/dev/null 2>&1 || die "需要 Docker Compose v2"
for host in "$ADMIN_DOMAIN" "$API_DOMAIN" "$USER_DOMAIN"; do
  getent ahosts "$host" >/dev/null 2>&1 || die "$host DNS 尚未解析到服务器"
done
for port in 80 443; do
  ss -ltnH "sport = :$port" | grep -q . && die "TCP 端口 $port 已被占用"
done

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
mkdir -p "$INSTALL_DIR"/{etc,web/admin,web/user,scripts,backend}
cd "$INSTALL_DIR"

# Fetch and verify the official backend release binary for this machine's architecture.
curl -fL --retry 3 --retry-delay 2 "https://github.com/perfect-panel/backend/releases/download/$BACKEND_VERSION/ppanel-server-linux-$ARCH.tar.gz" -o "$TMP_DIR/backend.tar.gz"
printf '%s  %s\n' "$BACKEND_SHA256" "$TMP_DIR/backend.tar.gz" | sha256sum -c -
tar -xzf "$TMP_DIR/backend.tar.gz" -C "$TMP_DIR"
BACKEND_DIR="$TMP_DIR/ppanel-server-linux-$ARCH"
[[ -x "$BACKEND_DIR/ppanel-server" && -d "$BACKEND_DIR/etc" ]] || die "官方后端压缩包结构不符合预期"
install -m 0755 "$BACKEND_DIR/ppanel-server" backend/ppanel-server
cp -a "$BACKEND_DIR/etc/." backend/etc/

DB_PASSWORD="$(openssl rand -hex 32)"
REDIS_PASSWORD="$(openssl rand -hex 32)"
cat > .env <<EOF
POSTGRES_PASSWORD=$DB_PASSWORD
REDIS_PASSWORD=$REDIS_PASSWORD
PPANEL_DB=postgres://ppanel:$DB_PASSWORD@postgres:5432/ppanel?sslmode=disable
PPANEL_REDIS=redis://:$REDIS_PASSWORD@redis:6379/0
PPANEL_SERVER_IMAGE=$BACKEND_IMAGE
EOF
chmod 600 .env

curl -fL --retry 3 --retry-delay 2 "https://github.com/perfect-panel/frontend/releases/download/$FRONTEND_VERSION/ppanel-admin-web-with-api.tar.gz" -o "$TMP_DIR/admin.tar.gz"
curl -fL --retry 3 --retry-delay 2 "https://github.com/perfect-panel/frontend/releases/download/$FRONTEND_VERSION/ppanel-user-web-with-api.tar.gz" -o "$TMP_DIR/user.tar.gz"
printf '%s  %s\n' "$ADMIN_SHA256" "$TMP_DIR/admin.tar.gz" | sha256sum -c -
printf '%s  %s\n' "$USER_SHA256" "$TMP_DIR/user.tar.gz" | sha256sum -c -
for archive in "$TMP_DIR/admin.tar.gz" "$TMP_DIR/user.tar.gz"; do
  tar -tzf "$archive" >/dev/null
  if tar -tzf "$archive" | awk 'BEGIN{bad=0} /^\//{bad=1} {n=split($0,a,"/"); for(i=1;i<=n;i++) if(a[i]=="..") bad=1} END{exit bad?0:1}'; then
    die "前端压缩包包含不安全路径"
  fi
done
tar -xzf "$TMP_DIR/admin.tar.gz" -C web/admin
tar -xzf "$TMP_DIR/user.tar.gz" -C web/user
[[ -s web/admin/index.html && -s web/user/index.html ]] || die "前端发布包缺少根目录 index.html"
printf '%s\n' "$FRONTEND_VERSION" > web/admin/version.lock
printf '%s\n' "$FRONTEND_VERSION" > web/user/version.lock

# Pre-seed the public browser origins while leaving AccessSecret empty.
# The official backend completes this file from PPANEL_DB / PPANEL_REDIS on
# first boot, generates JwtAuth.AccessSecret, and preserves AllowedOrigins.
cat > etc/ppanel.yaml <<'EOF'
AllowedOrigins:
  - "https://admin.258158.xyz"
  - "https://jokercloud.258158.xyz"
JwtAuth:
  AccessSecret: ""
EOF
chown 65532:65532 etc/ppanel.yaml
chmod 600 etc/ppanel.yaml
curl -fsSL "$BASE_URL/compose.yaml" -o compose.yaml
curl -fsSL "$BASE_URL/Dockerfile" -o Dockerfile
curl -fsSL "$BASE_URL/scripts/backup.sh" -o scripts/backup.sh
curl -fsSL "$BASE_URL/scripts/restore.sh" -o scripts/restore.sh
chmod 700 scripts/backup.sh scripts/restore.sh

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
  reverse_proxy ppanel:8080
}
EOF

docker build --pull -t "$BACKEND_IMAGE" .
docker compose config --quiet || die "Compose 配置校验失败"
docker compose pull postgres redis caddy
docker compose up -d
echo "等待后端 readiness..."
ready=0
for _ in $(seq 1 90); do
  if curl -fsS http://127.0.0.1:8080/readyz >/dev/null 2>&1; then ready=1; break; fi
  sleep 2
done
docker compose ps
[[ "$ready" -eq 1 ]] || { docker compose logs --tail=150 ppanel; die "后端未通过 readiness 检查"; }
echo
echo "PPanel $BACKEND_VERSION + 前端 $FRONTEND_VERSION 已启动并通过后端 readiness 检查。"
echo "管理端：https://$ADMIN_DOMAIN"
echo "用户端：https://$USER_DOMAIN"
echo "API：https://$API_DOMAIN"
echo "首次管理员密码仅在首次启动日志输出：docker logs ppanel-server"
echo "首次登录后请立即修改密码。部署目录：$INSTALL_DIR"
