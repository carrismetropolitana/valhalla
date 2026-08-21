# Valhalla - DEPRECATED

THIS REPOSITORY IS DEPRECATED. WE HAVE A NEW VERSION IN GO_INFRA (https://github.com/tmlmobilidade/go-infra/tree/main/servers/valhalla) REPOSITORY USING TERRAFORM.

--------------------------------
Valhalla is a routing engine for OpenStreetMap data. It is used to calculate routes and directions for vehicles, pedestrians, and cyclists. 

This project is a Dockerized Valhalla setup with a daily update script for the Portugal OSM extract in order to keep the tiles up to date.

## Prerequisites

- Docker
- Docker Compose
- wget
- cron

## Steps that were followed to create valhalla:
### Create Valhalla folder structure

```bash
sudo mkdir -p /opt/valhalla/custom_files
sudo chown -R $USER:$USER /opt/valhalla
cd /opt/valhalla
```

Your structure will become:

```txt
/opt/valhalla
  docker-compose.yml
  update-portugal-osm.sh
  update.log
  custom_files/
    portugal-latest.osm.pbf
    valhalla.json
    valhalla_tiles/
    valhalla_tiles.tar
    backups/
```

---

### Download Portugal OSM extract for the first time

```bash
cd /opt/valhalla

wget -O custom_files/portugal-latest.osm.pbf \
  https://download.geofabrik.de/europe/portugal-latest.osm.pbf
```

---

### Create `docker-compose.yml`

```bash
nano /opt/valhalla/docker-compose.yml
```

Paste this:

```yaml
services:
  valhalla:
    image: ghcr.io/valhalla/valhalla-scripted:latest
    container_name: valhalla
    restart: unless-stopped

    ports:
      - "127.0.0.1:8002:8002"

    volumes:
      - ./custom_files:/custom_files

    environment:
      - server_threads=4
      - serve_tiles=True
      - use_tiles_ignore_pbf=False
      - tileset_name=valhalla_tiles
      - build_elevation=False
      - build_admins=False
      - build_time_zones=False
      - build_transit=False
      - build_tar=True
      - force_rebuild=False
      - update_existing_config=True
```

The Docker Valhalla image expects the OSM extract inside `custom_files`, mounted as `/custom_files` in the container. The documented quick-start uses this same pattern with `custom_files` and port `8002`. ([GitHub][1])

Important detail:

```yaml
use_tiles_ignore_pbf=False
```

Keep this as `False` because you want the container to notice the changed `.osm.pbf` and rebuild tiles. The template docs describe `use_tiles_ignore_pbf=True` as loading the existing tile tar directly, which is not what you want for daily PBF replacement. ([GitHub][2])

Also, this line keeps Valhalla private to the VM:

```yaml
ports:
  - "127.0.0.1:8002:8002"
```

That means your backend can call it, but the public internet cannot.

---

### Start Valhalla for the first time

```bash
cd /opt/valhalla
docker compose up -d
```

Watch logs:

```bash
docker logs -f valhalla
```

The first run will take a while because Valhalla needs to build routing tiles from `portugal-latest.osm.pbf`.

When the logs calm down, test:

```bash
curl "http://127.0.0.1:8002/status"
```

If `/status` does not return something useful depending on the image/version, test with a route:

```bash
curl -G "http://127.0.0.1:8002/route" \
  --data-urlencode 'json={
    "locations": [
      { "lat": 38.7223, "lon": -9.1393 },
      { "lat": 38.7369, "lon": -9.1427 }
    ],
    "costing": "bus",
    "directions_options": { "units": "kilometers" }
  }'
```

You should receive a JSON route response.

### Create the daily update script

Create:

```bash
nano /opt/valhalla/update-portugal-osm.sh
```

Paste:

```bash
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

echo "[valhalla-update] Testing Valhalla route endpoint..."

if curl -fsS -G "http://127.0.0.1:8002/route" \
  --data-urlencode 'json={
    "locations": [
      { "lat": 38.7223, "lon": -9.1393 },
      { "lat": 38.7369, "lon": -9.1427 }
    ],
    "costing": "bus",
    "directions_options": { "units": "kilometers" }
  }' > /tmp/valhalla-test-response.json; then

  echo "[valhalla-update] Health check succeeded."

else
  echo "[valhalla-update] WARNING: Health check failed."
  echo "[valhalla-update] Check logs with: docker logs valhalla"
fi

echo "[valhalla-update] Finished at $(date -Is)"
```

Make it executable:

```bash
chmod +x /opt/valhalla/update-portugal-osm.sh
```

Test it manually once:

```bash
/opt/valhalla/update-portugal-osm.sh
```

Watch logs:

```bash
docker logs -f valhalla
```

---

### Add the cron job for 04:00 every day

Open crontab:

```bash
crontab -e
```

Add:

```cron
0 4 * * * /opt/valhalla/update-portugal-osm.sh >> /opt/valhalla/update.log 2>&1
```

Check that it was saved:

```bash
crontab -l
```

Now every day at **04:00 VM local time**, it will:

```txt
1. Download latest portugal-latest.osm.pbf
2. Save previous PBF in backups/
3. Replace the PBF
4. Delete old Valhalla tiles
5. Recreate the Valhalla container
6. Trigger tile rebuild
7. Run a basic test route
8. Log everything to /opt/valhalla/update.log
```

Since your timezone is Portugal/Lisbon, make sure the VM timezone is also Lisbon:

```bash
timedatectl
```

If needed:

```bash
sudo timedatectl set-timezone Europe/Lisbon
```