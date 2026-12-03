#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="/home/karl/projeto-ronaldo"
IMAGE_NAME="projeto-ronaldo-web"
HEALTH_URL="http://localhost:8000/health/"

cd "$PROJECT_DIR"

echo "=== [1/5] Salvando ponto de restauracao (Git + Imagem) ==="
PREV_COMMIT=$(git rev-parse HEAD)
HAS_ROLLBACK_IMAGE=false

if docker image inspect "${IMAGE_NAME}:latest" >/dev/null 2>&1; then
    docker tag "${IMAGE_NAME}:latest" "${IMAGE_NAME}:rollback"
    HAS_ROLLBACK_IMAGE=true
    echo "Snapshot salvo: commit ${PREV_COMMIT:0:7}"
fi

rollback() {
    echo "!!! FALHA NO DEPLOY - INICIANDO ROLLBACK !!!"
    git reset --hard "$PREV_COMMIT"
    if [ "$HAS_ROLLBACK_IMAGE" = true ]; then
        docker tag "${IMAGE_NAME}:rollback" "${IMAGE_NAME}:latest"
        docker compose up -d --no-build web
    else
        docker compose up -d --build web
    fi
    echo "=== Rollback concluido para ${PREV_COMMIT:0:7} ==="
    exit 1
}

echo "=== [2/5] Atualizando codigo e construindo imagem ==="
git pull origin master || rollback
docker compose build web || rollback

echo "=== [3/5] Aplicando migracoes e reiniciando web ==="
docker compose run --rm web python manage.py migrate --noinput || rollback
docker compose up -d web || rollback

echo "=== [4/5] Validando Healthcheck ==="
SUCCESS=false
for i in {1..10}; do
    STATUS=$(curl -s -o /dev/null -w "%{http_code}" "$HEALTH_URL" || true)
    if [ "$STATUS" = "200" ]; then
        SUCCESS=true
        break
    fi
    echo "Tentativa $i/10: HTTP $STATUS..."
    sleep 2
done

[ "$SUCCESS" = false ] && rollback

echo "=== [5/5] Deploy concluido! Commit: $(git rev-parse --short HEAD) ==="
