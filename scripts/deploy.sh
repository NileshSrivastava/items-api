#!/usr/bin/env bash
# Deploys a Docker image on this host, health-checks it, and rolls back on failure.
#
# Usage: deploy.sh <image:tag> <environment> <host_port>
#   e.g. deploy.sh nilesh/items-api:sha-1a2b3c4 qa 8080
#
# Optional: if ENV_FILE points to a file, it is passed to the container (--env-file).

set -euo pipefail

IMAGE="${1:?image:tag is required}"
APP_ENV="${2:?environment is required}"
HOST_PORT="${3:?host port is required}"

CONTAINER="items-api-${APP_ENV}"
HEALTH_URL="http://127.0.0.1:${HOST_PORT}/health"
HEALTH_RETRIES=15
HEALTH_SLEEP=2

log() { echo "[$(date '+%F %T')] $*"; }

# Remember what is running now so we can roll back to it
PREVIOUS_IMAGE="$(docker inspect --format '{{.Config.Image}}' "$CONTAINER" 2>/dev/null || true)"
log "Current image: ${PREVIOUS_IMAGE:-none}"
log "New image:     $IMAGE"

log "Pulling $IMAGE"
docker pull "$IMAGE"

start_container() {
  local image="$1"
  local env_args=()
  if [[ -n "${ENV_FILE:-}" && -f "$ENV_FILE" ]]; then
    env_args=(--env-file "$ENV_FILE")
  fi

  docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
  docker run -d \
    --name "$CONTAINER" \
    --restart unless-stopped \
    -p "${HOST_PORT}:3000" \
    -e APP_ENV="$APP_ENV" \
    -e APP_VERSION="${image##*:}" \
    "${env_args[@]}" \
    --log-opt max-size=10m --log-opt max-file=3 \
    "$image"
}

health_check() {
  for ((i = 1; i <= HEALTH_RETRIES; i++)); do
    if curl -fsS "$HEALTH_URL" >/dev/null; then
      log "Health check passed (attempt $i)"
      return 0
    fi
    log "Waiting for app... ($i/$HEALTH_RETRIES)"
    sleep "$HEALTH_SLEEP"
  done
  return 1
}

log "Starting $CONTAINER"
start_container "$IMAGE"

if health_check; then
  log "Deployment of $IMAGE to $APP_ENV succeeded"
  # Clean up dangling images, keep recent ones for quick rollback
  docker image prune -f >/dev/null
  exit 0
fi

log "Health check FAILED. Last container logs:"
docker logs --tail 50 "$CONTAINER" || true

if [[ -n "$PREVIOUS_IMAGE" ]]; then
  log "Rolling back to $PREVIOUS_IMAGE"
  start_container "$PREVIOUS_IMAGE"
  if health_check; then
    log "Rollback succeeded; $APP_ENV is running $PREVIOUS_IMAGE"
  else
    log "Rollback also failed. Manual action needed."
  fi
else
  log "No previous image to roll back to"
fi

exit 1
