#!/usr/bin/env bash
set -euo pipefail

VALHALLA_DIR="/opt/valhalla"
CUSTOM_DIR="$VALHALLA_DIR/custom_files"
PBF_NAME="portugal-latest.osm.pbf"
PBF_URL="https://download.geofabrik.de/europe/portugal-latest.osm.pbf"

cd "$VALHALLA_DIR"

echo ""
echo "============================================================"
echo "[valhalla-update] Starting update at $(date -Is)"
echo "============================================================"

mkdir -p "$CUSTOM_DIR/backups"

echo "[valhalla-update] Downloading latest Portugal OSM extract..."

wget -q --show-progress -O "$CUSTOM_DIR/$PBF_NAME.new" "$PBF_URL"

if [ ! -s "$CUSTOM_DIR/$PBF_NAME.new" ]; then
  echo "[valhalla-update] ERROR: Downloaded file is empty. Aborting."
  rm -f "$CUSTOM_DIR/$PBF_NAME.new"
  exit 1
fi

echo "[valhalla-update] Download complete."

if [ -f "$CUSTOM_DIR/$PBF_NAME" ]; then
  BACKUP_FILE="$CUSTOM_DIR/backups/$PBF_NAME.$(date +%Y%m%d-%H%M%S)"
  echo "[valhalla-update] Backing up previous PBF to $BACKUP_FILE"
  cp "$CUSTOM_DIR/$PBF_NAME" "$BACKUP_FILE"
fi

echo "[valhalla-update] Replacing PBF atomically..."
mv "$CUSTOM_DIR/$PBF_NAME.new" "$CUSTOM_DIR/$PBF_NAME"

echo "[valhalla-update] Removing old Valhalla tiles to force rebuild..."
rm -rf "$CUSTOM_DIR/valhalla_tiles"
rm -f "$CUSTOM_DIR/valhalla_tiles.tar"

echo "[valhalla-update] Recreating Valhalla container..."
docker compose up -d --force-recreate valhalla

echo "[valhalla-update] Waiting for Valhalla to start..."
sleep 20

echo "[valhalla-update] Testing Valhalla status endpoint..."

if docker compose exec -T nginx wget -qO- "http://valhalla:8002/status" > /tmp/valhalla-test-response.json; then

  echo "[valhalla-update] Health check succeeded."

else
  echo "[valhalla-update] WARNING: Health check failed."
  echo "[valhalla-update] Check logs with: docker logs valhalla"
fi

echo "[valhalla-update] Finished at $(date -Is)"