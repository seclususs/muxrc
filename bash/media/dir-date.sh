#!/data/data/com.termux/files/usr/bin/bash

##################
# Folder Date Sync
##################
set -euo pipefail

source "$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")/init.sh"

check_dependencies() {
  require_cmd exiftool date find realpath
}

validate_target() {
  local target="${1:-}"

  if [[ -z "${target}" ]]; then
    log_error "usage: media dirdate <dir>"
    return 1
  fi

  validate_dir_readable "${target}"
}

usage() {
  echo "usage: media dirdate <directory>"
  echo "set image exif and file dates from dd-mm-yyyy"
  echo "folder names using 12:00:00 as default time."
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

parse_folder_date() {
  local name="${1:-}"
  local dd mm yyyy parsed

  if [[ ! "${name}" =~ ^([0-9]{2})-([0-9]{2})-([0-9]{4})$ ]]; then
    return 1
  fi

  dd="${BASH_REMATCH[1]}"
  mm="${BASH_REMATCH[2]}"
  yyyy="${BASH_REMATCH[3]}"

  parsed=$(date -d "${yyyy}-${mm}-${dd}" "+%Y-%m-%d" 2> /dev/null || true)
  if [[ "${parsed}" != "${yyyy}-${mm}-${dd}" ]]; then
    return 1
  fi

  printf '%s:%s:%s 12:00:00\n' "${yyyy}" "${mm}" "${dd}"
}

collect_dir_images() {
  local dir_path="${1}"
  local -n _out_images="${2}"

  _out_images=()
  mapfile -d '' _out_images < <(
    find "${dir_path}" -maxdepth 1 -type f \
      \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \
      -o -iname '*.heic' -o -iname '*.heif' -o -iname '*.tif' -o -iname '*.tiff' \
      -o -iname '*.avif' -o -iname '*.dng' \) -print0
  )
}

try_queue_date_dir() {
  local dir_path="${1}"
  local -n _queue_dirs="${2}"
  local -n _queue_dates="${3}"
  local -n _queue_counts="${4}"
  local dir_name exif_dt
  local -a dir_images=()

  dir_name="$(basename -- "${dir_path}")"
  if [[ ! "${dir_name}" =~ ^[0-9]{2}-[0-9]{2}-[0-9]{4}$ ]]; then
    return 0
  fi

  if ! exif_dt=$(parse_folder_date "${dir_name}"); then
    log_warn "skip invalid date: ${dir_name}"
    return 0
  fi

  collect_dir_images "${dir_path}" dir_images
  if [[ ${#dir_images[@]} -gt 0 ]]; then
    _queue_dirs+=("${dir_path}")
    _queue_dates+=("${exif_dt}")
    _queue_counts+=("${#dir_images[@]}")
  fi
}

collect_date_targets() {
  local target_dir="${1}"
  local -n _out_dirs="${2}"
  local -n _out_dates="${3}"
  local -n _out_counts="${4}"
  local sub
  local -a sub_dirs=()

  _out_dirs=()
  _out_dates=()
  _out_counts=()

  try_queue_date_dir "${target_dir}" _out_dirs _out_dates _out_counts

  mapfile -d '' sub_dirs < <(find "${target_dir}" -mindepth 1 -maxdepth 1 -type d -print0)
  for sub in "${sub_dirs[@]}"; do
    try_queue_date_dir "${sub}" _out_dirs _out_dates _out_counts
  done
}

run_media_scan() {
  local target_dir="${1}"

  if command -v termux-media-scan > /dev/null 2>&1; then
    termux-media-scan -r -- "${target_dir}" || log_warn "media scan failed"
  else
    log_warn "termux-media-scan missing"
  fi
}

apply_dir_dates() {
  local target_dir="${1}"
  local -a matched_dirs=()
  local -a matched_dates=()
  local -a matched_counts=()
  local -a folder_images=()
  local total_images=0
  local count i offset
  local failed=0

  collect_date_targets "${target_dir}" matched_dirs matched_dates matched_counts

  for count in "${matched_counts[@]}"; do
    total_images=$((total_images + count))
  done

  if [[ "${total_images}" -eq 0 ]]; then
    log_info "no matching images found"
    return 0
  fi

  if ! prompt_confirm "update ${total_images} images?" "N"; then
    log_warn "aborted"
    return 1
  fi

  setup_timezone

  trap 'cleanup_spinner' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  start_spinner "updating image dates"

  for i in "${!matched_dirs[@]}"; do
    collect_dir_images "${matched_dirs[${i}]}" folder_images
    for ((offset = 0; offset < ${#folder_images[@]}; offset += 200)); do
      if ! exiftool -overwrite_original_in_place -m -q \
        "-AllDates=${matched_dates[${i}]}" \
        "-FileModifyDate=${matched_dates[${i}]}" \
        -- "${folder_images[@]:offset:200}" > /dev/null 2>&1; then
        failed=$((failed + 1))
      fi
    done
  done

  if [[ "${failed}" -gt 0 ]]; then
    stop_spinner "error" "some updates failed"
    trap - EXIT INT TERM
    return 1
  fi

  stop_spinner "success" "updated ${total_images} images"
  trap - EXIT INT TERM

  run_media_scan "${target_dir}"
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
  target="$(realpath -- "${target}")"
  apply_dir_dates "${target}"
}

main "$@"
