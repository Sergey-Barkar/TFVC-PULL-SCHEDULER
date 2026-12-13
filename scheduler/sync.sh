#  A container-based scheduler for syncing a TFVC repository with your local workspace. 
#  Copyright (C) 2026 Sergey Barkar
#
#  This library is free software; you can redistribute it and/or
#  modify it under the terms of the GNU Lesser General Public
#  License as published by the Free Software Foundation; either
#  version 2.1 of the License, or (at your option) any later version.
#
#  This library is distributed in the hope that it will be useful,
#  but WITHOUT ANY WARRANTY; without even the implied warranty of
#  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
#  Lesser General Public License for more details.
#
#  You should have received a copy of the GNU Lesser General Public
#  License along with this library; if not, write to the Free Software
#  Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301
#  USA

#!/usr/bin/env bash
set -euo pipefail

COLLECTION="${COLLECTION:?не задана COLLECTION}"
TFVC_PATH="${TFVC_PATH:?не задан TFVC_PATH}"
ADO_PAT="${ADO_PAT:?не задан ADO_PAT}"
WORKDIR="${WORKDIR:?не задан WORKDIR}"

COLLECTION="${COLLECTION%/}"
STATE_FILE="${WORKDIR}/.tfvc_last_changeset"
API_VER="api-version=6.0"

echo "[$(date '+%F %T')] Запуск синхронизации ($TFVC_PATH -> $WORKDIR)"
mkdir -p "$WORKDIR"

# 1. Determinate last CS
LATEST_CS=$(curl -fsSL -G -u :"$ADO_PAT" \
  --data-urlencode "searchCriteria.itemPath=${TFVC_PATH}" \
  --data-urlencode "\$top=1" \
  --data-urlencode "${API_VER}" \
  "${COLLECTION}/_apis/tfvc/changesets" | jq -r '.value[0].changesetId // empty')

if [[ -z "$LATEST_CS" ]]; then
  echo "[$(date '+%F %T')] ОШИБКА: не удалось получить последний changeset для $TFVC_PATH" >&2
  exit 1
fi


PREV_CS=""
[[ -f "$STATE_FILE" ]] && PREV_CS=$(cat "$STATE_FILE")

if [[ "$LATEST_CS" == "$PREV_CS" ]]; then
  echo "[$(date '+%F %T')] Изменений нет (changeset #${LATEST_CS}), файлов на диске: $(find "$WORKDIR" -type f ! -name '.tfvc_last_changeset' | wc -l)"
  exit 0
fi

# 2. First run: download full archive and unpack
if [[ -z "$PREV_CS" ]]; then
  echo "[$(date '+%F %T')] Первичная загрузка changeset #${LATEST_CS}..."
  TMP_DIR=$(mktemp -d)
  trap 'rm -rf "$TMP_DIR"' EXIT

  curl -fL --progress-bar -G -u :"$ADO_PAT" \
    -H "Accept: application/zip" \
    --data-urlencode "path=${TFVC_PATH}" \
    --data-urlencode "\$format=zip" \
    --data-urlencode "${API_VER}" \
    "${COLLECTION}/_apis/tfvc/items" -o "${TMP_DIR}/repo.zip"


  echo "[$(date '+%F %T')] Распаковка архива..."
  unzip -oq "${TMP_DIR}/repo.zip" -d "$WORKDIR"
  echo "$LATEST_CS" > "$STATE_FILE"
  echo "[$(date '+%F %T')] sync: OK (init #${LATEST_CS}), файлов на диске: $(find "$WORKDIR" -type f ! -name '.tfvc_last_changeset' | wc -l)"
  exit 0
fi

# 3. Incremental start: apply only new changesets
FROM_CS=$((PREV_CS + 1))
CHANGESETS=$(curl -fsSL -G -u :"$ADO_PAT" \
  --data-urlencode "searchCriteria.itemPath=${TFVC_PATH}" \
  --data-urlencode "searchCriteria.fromId=${FROM_CS}" \
  --data-urlencode "searchCriteria.toId=${LATEST_CS}" \
  --data-urlencode "searchCriteria.followRenames=true" \
  --data-urlencode "\$top=1000" \
  --data-urlencode "${API_VER}" \
  "${COLLECTION}/_apis/tfvc/changesets" | jq -r '[.value[].changesetId] | reverse | .[]')

SCOPE_PREFIX="${TFVC_PATH%/}/"

for CS in $CHANGESETS; do
  echo "[$(date '+%F %T')] Применяю changeset #${CS}..."
  CHANGES_JSON=$(curl -fsSL -G -u :"$ADO_PAT" \
    --data-urlencode "\$top=10000" \
    --data-urlencode "${API_VER}" \
    "${COLLECTION}/_apis/tfvc/changesets/${CS}/changes")

  echo "$CHANGES_JSON" | jq -c '.value[] | select(.item.isFolder != true)' | while IFS= read -r row; do
    CHANGE_TYPE=$(echo "$row" | jq -r '.changeType')
    ITEM_PATH=$(echo "$row" | jq -r '.item.path')
    SRC_SERVER_PATH=$(echo "$row" | jq -r '.sourceServerItem // empty')

    if [[ "$CHANGE_TYPE" == *"rename"* && -n "$SRC_SERVER_PATH" && "$SRC_SERVER_PATH" == "${SCOPE_PREFIX}"* ]]; then
      OLD_REL="${SRC_SERVER_PATH#"$SCOPE_PREFIX"}"
      rm -f "${WORKDIR}/${OLD_REL}"
    fi

    [[ "$ITEM_PATH" == "${SCOPE_PREFIX}"* ]] || continue
    REL_PATH="${ITEM_PATH#"$SCOPE_PREFIX"}"
    LOCAL_FILE="${WORKDIR}/${REL_PATH}"

    if [[ "$CHANGE_TYPE" == *"delete"* ]]; then
      echo "  - [delete] $REL_PATH"
      rm -f "$LOCAL_FILE"
    else
      echo "  + [$CHANGE_TYPE] $REL_PATH"
      mkdir -p "$(dirname "$LOCAL_FILE")"
      curl -fsSL -G -u :"$ADO_PAT" \
        --data-urlencode "path=${ITEM_PATH}" \
        --data-urlencode "versionType=Changeset" \
        --data-urlencode "version=${CS}" \
        --data-urlencode "${API_VER}" \
        "${COLLECTION}/_apis/tfvc/items" -o "$LOCAL_FILE"
    fi
  done
done

echo "$LATEST_CS" > "$STATE_FILE"
echo "[$(date '+%F %T')] sync: OK (changeset #${LATEST_CS}), файлов на диске: $(find "$WORKDIR" -type f ! -name '.tfvc_last_changeset' | wc -l)"
