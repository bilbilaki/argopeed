#!/usr/bin/env bash
set -euo pipefail

: "${GOPEED_API_URL:=http://gopeed:9999/api/v1/tasks?status=done}"
: "${POLL_INTERVAL:=20}"
: "${RCLONE_CONFIG:=/etc/rclone/rclone.conf}"
: "${RCLONE_OPTIONS_FILE:=/etc/rclone/rclone_options.conf}"
: "${DOWNLOADS_DIR:=/downloads}"
: "${STATE_FILE:=/state/processed_tasks.txt}"

if [[ -f "${RCLONE_OPTIONS_FILE}" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "${RCLONE_OPTIONS_FILE}"
  set +a
fi

if [[ -z "${REMOTE_PATH:-}" ]]; then
  REMOTE_PATH="$(awk -F'[][]' '/^\[.*\]/{print $2; exit}' "${RCLONE_CONFIG}"):/"
fi

if [[ -z "${REMOTE_PATH:-}" ]]; then
  echo "REMOTE_PATH is empty. Set it in rclone_options.conf or env." >&2
  exit 1
fi

mkdir -p "$(dirname "${STATE_FILE}")" "${DOWNLOADS_DIR}"
touch "${STATE_FILE}"

echo "Gopeed API: ${GOPEED_API_URL}"
echo "Downloads: ${DOWNLOADS_DIR}"
echo "Remote: ${REMOTE_PATH}"

after_success() {
  local task_id="$1"
  printf '%s\n' "${task_id}" >>"${STATE_FILE}"
}

already_processed() {
  local task_id="$1"
  grep -Fxq "${task_id}" "${STATE_FILE}" 2>/dev/null
}

while true; do
  response="$(curl -fsS -H 'accept: application/json' "${GOPEED_API_URL}" || true)"

  if [[ -z "${response}" ]]; then
    sleep "${POLL_INTERVAL}"
    continue
  fi

  if ! echo "${response}" | jq -e '.code == 0' >/dev/null 2>&1; then
    sleep "${POLL_INTERVAL}"
    continue
  fi

  while IFS=$'\t' read -r task_id task_name; do
    [[ -z "${task_id}" ]] && continue

    if already_processed "${task_id}"; then
      continue
    fi

    if [[ -z "${task_name}" || "${task_name}" == "null" ]]; then
      echo "Skipping task ${task_id}: missing file name"
      after_success "${task_id}"
      continue
    fi

    src_file="${DOWNLOADS_DIR}/${task_name}"

    if [[ ! -f "${src_file}" ]]; then
      echo "Task ${task_id} done but file not found: ${src_file}"
      continue
    fi

    echo "Moving ${src_file} -> ${REMOTE_PATH}"
    if rclone move "${src_file}" "${REMOTE_PATH}" --config "${RCLONE_CONFIG}"; then
      after_success "${task_id}"
      echo "Moved task ${task_id}"
    else
      echo "Failed moving ${src_file}"
    fi
  done < <(echo "${response}" | jq -r '.data[]? | select(.status == "done") | [.id, (.name // .meta.opts.name // "")] | @tsv')

  sleep "${POLL_INTERVAL}"
done
