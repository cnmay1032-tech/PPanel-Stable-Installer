#!/usr/bin/env bash
set -Eeuo pipefail
REPO="cnmay1032-tech/PPanel-Stable-Installer"
BASE_URL="https://raw.githubusercontent.com/$REPO/main"
if [[ $EUID -ne 0 ]]; then echo "请使用 root 运行：curl -fsSL $BASE_URL/install.sh | sudo bash"; exit 1; fi
. /etc/os-release
if [[ "${ID:-}" != debian ]]; then echo "仅支持 Debian 12 / 13"; exit 1; fi
case "${VERSION_ID%%.*}" in 12|13) ;; *) echo "仅支持 Debian 12 / 13"; exit 1 ;; esac
command -v curl >/dev/null || { apt-get update; apt-get install -y curl ca-certificates; }
tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
curl -fsSL "$BASE_URL/scripts/install-panel.sh" -o "$tmp"
[[ -r /dev/tty ]] || { echo "需要交互式终端运行安装器" >&2; exit 1; }
bash "$tmp" "${PPANEL_INSTALL_DIR:-/opt/ppanel}" </dev/tty
