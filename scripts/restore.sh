#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
INSTALL_DIR="${PPANEL_INSTALL_DIR:-/opt/ppanel}"
die(){ echo "ERROR: $*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "run as root"
[[ $# -eq 2 ]] || die "usage: restore.sh <backup.dump> <backup-config.tar.gz>"
DUMP="$(realpath "$1")"
ARCHIVE="$(realpath "$2")"
[[ -s "$DUMP" && -s "$ARCHIVE" ]] || die "backup files are missing or empty"
[[ -d "$INSTALL_DIR" && -f "$INSTALL_DIR/compose.yaml" ]] || die "PPanel installation not found"
command -v docker >/dev/null || die "docker is required"
echo "WARNING: this REPLACES the current PPanel database and installation configuration."
read -r -p "Type RESTORE to continue: " answer
[[ "$answer" == RESTORE ]] || exit 1
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
tar -tzf "$ARCHIVE" >/dev/null || die "invalid config archive"
tar -xzf "$ARCHIVE" -C "$tmp"
[[ -f "$tmp/config/.env" && -f "$tmp/config/compose.yaml" && -f "$tmp/config/etc/ppanel.yaml" ]] || die "archive missing required config files"
# Replace the deployment metadata first so the database is restored using the backup's credentials and image configuration.
cp "$tmp/config/.env" "$INSTALL_DIR/.env"
cp "$tmp/config/compose.yaml" "$INSTALL_DIR/compose.yaml"
cp "$tmp/config/Caddyfile" "$INSTALL_DIR/Caddyfile"
rm -rf "${INSTALL_DIR:?}/etc" "${INSTALL_DIR:?}/web"
cp -a "$tmp/config/etc" "$INSTALL_DIR/etc"
cp -a "$tmp/config/web" "$INSTALL_DIR/web"
chmod 600 "$INSTALL_DIR/.env" "$INSTALL_DIR/etc/ppanel.yaml"
chown 65532:65532 "$INSTALL_DIR/etc/ppanel.yaml"
cd "$INSTALL_DIR"
docker compose down
docker compose up -d postgres
ready=0
for _ in {1..60}; do
  if docker compose exec -T postgres pg_isready -U ppanel -d ppanel >/dev/null 2>&1; then ready=1; break; fi
  sleep 2
done
[[ "$ready" -eq 1 ]] || die "PostgreSQL did not become ready"
docker compose exec -T postgres dropdb -U ppanel --if-exists ppanel
docker compose exec -T postgres createdb -U ppanel -O ppanel ppanel
docker compose exec -T postgres pg_restore -U ppanel -d ppanel --no-owner --no-privileges < "$tmp/restore.dump"
docker compose up -d
echo "Restore commands completed. Verify /readyz, Caddy TLS, admin login and critical business workflows before returning service to users."
