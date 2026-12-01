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
# Reject absolute paths, parent traversal and links before extracting an archive.
if tar -tzf "$ARCHIVE" | awk 'BEGIN{bad=0} /^\//{bad=1} {n=split($0,a,"/"); for(i=1;i<=n;i++) if(a[i]=="..") bad=1} END{exit bad?0:1}'; then
  die "config archive contains an unsafe path"
fi
if tar -tvzf "$ARCHIVE" | awk 'substr($0,1,1)=="l" || substr($0,1,1)=="h" {bad=1} END{exit bad?0:1}'; then
  die "config archive contains links; refusing extraction"
fi
tar --no-same-owner --no-same-permissions -xzf "$ARCHIVE" -C "$tmp"
[[ -f "$tmp/config/.env" && -f "$tmp/config/compose.yaml" && -f "$tmp/config/etc/ppanel.yaml" ]] || die "archive missing required config files"
# Validate the PostgreSQL custom-format dump before stopping services.
docker run --rm --network host -v "$DUMP:/backup.dump:ro" postgres:16.16 pg_restore --list /backup.dump >/dev/null || die "invalid PostgreSQL dump"
cp "$DUMP" "$tmp/restore.dump"
cd "$INSTALL_DIR"
docker compose down
docker compose up -d postgres
ready=0
for _ in {1..60}; do
  if docker compose exec -T postgres pg_isready -U ppanel -d ppanel >/dev/null 2>&1; then ready=1; break; fi
  sleep 2
done
[[ "$ready" -eq 1 ]] || die "PostgreSQL did not become ready"
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
old_db="ppanel_before_restore_$stamp"
docker compose exec -T postgres dropdb -U ppanel --if-exists ppanel_restore
docker compose exec -T postgres createdb -U ppanel -O ppanel ppanel_restore
docker compose exec -T postgres pg_restore -U ppanel -d ppanel_restore --no-owner --no-privileges --exit-on-error < "$tmp/restore.dump"
# Swap only after the staged restore has completed successfully. Keep the old DB for rollback.
docker compose exec -T postgres psql -v ON_ERROR_STOP=1 -U ppanel -d postgres -c "ALTER DATABASE ppanel RENAME TO $old_db"
if ! docker compose exec -T postgres psql -v ON_ERROR_STOP=1 -U ppanel -d postgres -c "ALTER DATABASE ppanel_restore RENAME TO ppanel"; then
  docker compose exec -T postgres psql -v ON_ERROR_STOP=1 -U ppanel -d postgres -c "ALTER DATABASE $old_db RENAME TO ppanel" || true
  die "database swap failed; original database was retained"
fi
# Apply the matching deployment files only after the database swap succeeds.
cp "$tmp/config/.env" "$INSTALL_DIR/.env"
cp "$tmp/config/compose.yaml" "$INSTALL_DIR/compose.yaml"
cp "$tmp/config/Caddyfile" "$INSTALL_DIR/Caddyfile"
rm -rf "${INSTALL_DIR:?}/etc" "${INSTALL_DIR:?}/web"
cp -a "$tmp/config/etc" "$INSTALL_DIR/etc"
cp -a "$tmp/config/web" "$INSTALL_DIR/web"
chmod 600 "$INSTALL_DIR/.env" "$INSTALL_DIR/etc/ppanel.yaml"
chown 65532:65532 "$INSTALL_DIR/etc/ppanel.yaml"
docker compose up -d
echo "Restore commands completed. Original database retained as $old_db. Verify /readyz, Caddy TLS, admin login and critical business workflows before returning service to users."
