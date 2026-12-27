#!/data/data/com.termux/files/usr/bin/bash

################
# Meta Date Sync
################
set -euo pipefail

source "$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")/init.sh"

check_dependencies() {
  require_cmd exiftool find
}

validate_target() {
  local target="${1:-}"

  if [[ -z "${target}" ]]; then
    log_error "usage: media sync <target>"
    return 1
  fi

  validate_target_readable "${target}" || return 1

  if [[ -f "${target}" ]]; then
    validate_file_writable "${target}" || return 1
  elif [[ -d "${target}" ]] && [[ ! -w "${target}" ]]; then
    log_error "target directory not writable"
    return 1
  fi
}

usage() {
  echo "usage: media sync <target>"
  echo ""
  echo "sync file dates with internal exif dates."
}

sync_metadata_dates() {
  local target="$1"

  if [[ -d "${target}" ]]; then
    local find_target="${target}"
    [[ "${find_target}" == -* ]] && find_target="./${find_target}"
    local file_count=0
    if ! file_count=$(find "${find_target}" -type f -print0 2> /dev/null | tr -dc '\0' | wc -c); then
      log_error "failed to list files"
      return 1
    fi
    if [[ "${file_count}" -eq 0 ]]; then
      log_info "no files found in '${target}'"
      return 0
    fi

    if ! prompt_confirm "sync ${file_count} files?" "N"; then
      log_warn "aborted"
      return 1
    fi
  fi

  setup_timezone

  trap 'cleanup_spinner' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  start_spinner "syncing metadata dates"

  # -api QuickTimeUTC converts local file time to UTC for QuickTime/MP4 container standards
  if exiftool -r -P -overwrite_original_in_place -api QuickTimeUTC -d "%Y:%m:%d %H:%M:%S" -m -q \
    "-AllDates<FileModifyDate" \
    "-TrackCreateDate<FileModifyDate" \
    "-TrackModifyDate<FileModifyDate" \
    "-MediaCreateDate<FileModifyDate" \
    "-MediaModifyDate<FileModifyDate" \
    "-QuickTime:CreationDate<FileModifyDate" \
    "-CreationTime<FileModifyDate" \
    -- "${target}" > /dev/null 2>&1; then
    stop_spinner "success" "metadata dates synced"
    trap - EXIT INT TERM
  else
    stop_spinner "error" "metadata date sync failed"
    trap - EXIT INT TERM
    return 1
  fi
}

main() {
  if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
  fi

  local target="${1:-}"

  validate_target "${target}" || exit 1
  check_dependencies || exit 1
  require_non_root || exit 1
  sync_metadata_dates "${target}"
}

main "$@"
