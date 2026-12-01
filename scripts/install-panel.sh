#!/usr/bin/env bash
set -Eeuo pipefail
INSTALL_DIR="${1:-/opt/ppanel}"
BASE_URL="https://raw.githubusercontent.com/cnmay1032-tech/PPanel-Stable-Installer/main"
die(){ echo "错误：$*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "请使用 root 运行"
. /etc/os-release
[[ "${ID:-}" == debian && ( "${VERSION_ID%%.*}" == 12 || "${VERSION_ID%%.*}" == 13 ) ]] || die "仅支持 Debian 12/13"
echo "========== PPanel 稳定版安装 =========="
echo "1) LTS 长期稳定版（官方后端 LTS）"
echo "2) 最新正式版（后端 latest 功能线）"
echo "3) 自定义后端镜像标签"
echo "0) 退出"
read -r -p "请选择 [1]: " choice
case "${choice:-1}" in
  1) SERVER_TAG=lts ;;
  2) SERVER_TAG=latest ;;
  3) read -r -p "输入后端镜像标签: " SERVER_TAG; [[ "$SERVER_TAG" =~ ^[A-Za-z0-9._-]+$ ]] || die "标签格式无效" ;;
  0) exit 0 ;;
  *) die "无效选项" ;;
esac
echo "注意：本安装器部署后端 + PostgreSQL + Redis。当前官方前端为独立构建/部署方式，未确认同步 LTS 前端镜像标签，不会混用旧前端镜像。"
read -r -p "继续安装后端服务？[y/N] " confirm
[[ "$confirm" =~ ^[Yy]$ ]] || exit 0
command -v docker >/dev/null || { apt-get update; apt-get install -y ca-certificates curl; curl -fsSL https://get.docker.com | sh; }
docker compose version >/dev/null 2>&1 || die "需要 Docker Compose v2"
mkdir -p "$INSTALL_DIR/etc"; cd "$INSTALL_DIR"
[[ ! -e compose.yaml && ! -e .env && ! -e etc/ppanel.yaml ]] || die "$INSTALL_DIR 已有部署文件，为避免覆盖停止安装"
command -v openssl >/dev/null || { apt-get update; apt-get install -y openssl; }
DB_PASSWORD="$(openssl rand -hex 24)"; REDIS_PASSWORD="$(openssl rand -hex 24)"
cat > .env <<EOF
POSTGRES_PASSWORD=$DB_PASSWORD
REDIS_PASSWORD=$REDIS_PASSWORD
PPANEL_DB=postgres://ppanel:$DB_PASSWORD@postgres:5432/ppanel?sslmode=disable
PPANEL_REDIS=redis://:$REDIS_PASSWORD@redis:6379/0
PPANEL_SERVER_TAG=$SERVER_TAG
EOF
chmod 600 .env
curl -fsSL "$BASE_URL/compose.yaml" -o compose.yaml
touch etc/ppanel.yaml; chown 65532:65532 etc/ppanel.yaml; chmod 600 etc/ppanel.yaml
docker compose pull
docker compose up -d
echo "等待后端健康检查..."
ready=0
for i in $(seq 1 60); do
  if curl -fsS http://127.0.0.1:8080/readyz >/dev/null 2>&1; then ready=1; break; fi
  sleep 5
done
docker compose ps
if [[ "$ready" -eq 1 ]]; then
  echo "后端就绪检查通过。"
else
  echo "后端尚未通过 /readyz；请检查：docker compose logs --tail=100 ppanel"
  exit 1
fi
echo "后端地址：http://服务器IP:8080"
echo "首次管理员凭据请查看：docker logs ppanel-server"
echo "安装目录：$INSTALL_DIR"
echo "注意：管理端/用户端前端尚未部署；当前不是完整 Web 面板安装。"
