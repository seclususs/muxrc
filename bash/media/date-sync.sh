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

  if [[ ! -e "${target}" ]]; then
    log_error "target '${target}' not found"
    return 1
  fi

  if [[ ! -r "${target}" ]]; then
    log_error "target '${target}' not readable"
    return 1
  fi

  return 0
}

usage() {
  echo "usage: media sync <file_or_directory>"
  echo "sync file modification timestamps with internal"
  echo "exif creation dates (QuickTime UTC compatible)."
}

setup_timezone() {
  # Android does not export TZ by default; fetch from system property for Perl/exiftool
  if [[ -z "${TZ:-}" ]] && command -v getprop > /dev/null 2>&1; then
    local sys_tz
    sys_tz=$(getprop persist.sys.timezone 2> /dev/null || true)
    if [[ -n "${sys_tz}" ]]; then
      export TZ="${sys_tz}"
    fi
  fi
}

sync_metadata_dates() {
  local target="$1"

  if [[ -d "${target}" ]]; then
    local file_count=0
    file_count=$(find "${target}" -type f 2> /dev/null | wc -l || echo 0)
    if [[ "${file_count}" -eq 0 ]]; then
      log_info "no files found in '${target}'"
      return 0
    fi

    local confirm=""
    log_prompt "sync ${file_count} files? [y/N]: "
    read -r confirm
    if [[ ! "${confirm}" =~ ^[Yy]$ ]]; then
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
    "${target}" > /dev/null 2>&1; then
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
