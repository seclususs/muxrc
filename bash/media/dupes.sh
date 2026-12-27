#!/data/data/com.termux/files/usr/bin/bash

########################
# Duplicate File Cleaner
########################
set -euo pipefail

source "$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")/init.sh"

CURRENT_TMP_DIR=""

cleanup() {
  cleanup_spinner
  if [[ -n "${CURRENT_TMP_DIR:-}" && -d "${CURRENT_TMP_DIR}" ]]; then
    rm -rf -- "${CURRENT_TMP_DIR}" 2> /dev/null || true
  fi
}

check_dependencies() {
  require_cmd find stat sha256sum sort xargs tr wc
}

validate_target_dir() {
  local target_dir="${1:-}"

  if [[ -z "${target_dir}" ]]; then
    log_error "usage: media dupes <dir>"
    return 1
  fi

  validate_dir_readable "${target_dir}"
}

usage() {
  echo "usage: media dupes <dir>"
  echo ""
  echo "find and delete duplicates via sha256."
}

scan_file_sizes() {
  local target_dir="${1:-}"
  local tmp_dir="${2:-}"

  if [[ -z "${target_dir}" || -z "${tmp_dir}" ]]; then
    return 1
  fi

  local find_dir="${target_dir}"
  [[ "${find_dir}" == -* ]] && find_dir="./${find_dir}"

  start_spinner "scanning '${target_dir}'"
  find "${find_dir}" -type f -size +0c -print0 | xargs -r0 stat --printf '%s\0%n\0' > "${tmp_dir}/all_files.bin"
  stop_spinner "success" "scanning complete"

  local -A size_count=()
  local size="" file=""
  while IFS= read -r -d '' size && IFS= read -r -d '' file; do
    size_count["${size}"]=$((${size_count["${size}"]:-0} + 1))
  done < "${tmp_dir}/all_files.bin"

  : > "${tmp_dir}/candidates.bin"
  while IFS= read -r -d '' size && IFS= read -r -d '' file; do
    if ((${size_count["${size}"]:-0} > 1)); then
      printf '%s\0' "${file}" >> "${tmp_dir}/candidates.bin"
    fi
  done < "${tmp_dir}/all_files.bin"
}

hash_potential_duplicates() {
  local tmp_dir="${1:-}"

  if [[ -z "${tmp_dir}" ]]; then
    return 1
  fi

  local -a candidates=()
  mapfile -d '' candidates < "${tmp_dir}/candidates.bin"

  local total=${#candidates[@]}
  local idx=0
  local file

  : > "${tmp_dir}/hashed.bin"

  for file in "${candidates[@]}"; do
    idx=$((idx + 1))
    log_progress "${idx}" "${total}" "hashing dupes"
    sha256sum -z -- "${file}" >> "${tmp_dir}/hashed.bin"
  done

  clear_progress

  local -A hash_count=()
  local entry="" hash=""
  while IFS= read -r -d '' entry; do
    hash="${entry:0:64}"
    hash_count["${hash}"]=$((${hash_count["${hash}"]:-0} + 1))
  done < "${tmp_dir}/hashed.bin"

  : > "${tmp_dir}/dup_files.bin"
  while IFS= read -r -d '' entry; do
    hash="${entry:0:64}"
    if ((${hash_count["${hash}"]:-0} > 1)); then
      printf '%s\0' "${entry}" >> "${tmp_dir}/dup_files.bin"
    fi
  done < "${tmp_dir}/hashed.bin"
}

display_duplicates_and_collect_deletions() {
  local tmp_dir="${1:-}"

  if [[ -z "${tmp_dir}" ]]; then
    return 1
  fi

  local total_dupe_sets=0
  local current_hash=""
  local hash=""
  local file=""
  local display_file=""
  local entry=""

  : > "${tmp_dir}/to_delete.bin"
  log_warn "duplicates:"

  LC_ALL=C sort -z -k1,1 "${tmp_dir}/dup_files.bin" > "${tmp_dir}/dup_sorted.bin"

  while IFS= read -r -d '' entry; do
    hash="${entry:0:64}"
    file="${entry:66}"
    display_file="${file//$'\n'/\\n}"

    if [[ "${hash}" != "${current_hash}" ]]; then
      current_hash="${hash}"
      total_dupe_sets=$((total_dupe_sets + 1))
      log_info "[grp ${total_dupe_sets}] ${hash:0:8}"
      log_success "keep: ${display_file}"
    else
      log_warn "del : ${display_file}"
      printf '%s\0' "${file}" >> "${tmp_dir}/to_delete.bin"
    fi
  done < "${tmp_dir}/dup_sorted.bin"
}

confirm_and_delete() {
  local delete_list="${1:-}"

  if [[ -z "${delete_list}" || ! -f "${delete_list}" ]]; then
    return 0
  fi

  local total_to_delete

  total_to_delete=$(tr -dc '\0' < "${delete_list}" | wc -c)
  if [[ "${total_to_delete}" -eq 0 ]]; then
    return 0
  fi

  if prompt_confirm "delete ${total_to_delete} files?" "N"; then
    start_spinner "deleting duplicates"
    xargs -r0 rm -f -- < "${delete_list}"
    stop_spinner "success" "deleted ${total_to_delete} files"
  else
    log_warn "aborted"
  fi
}

main() {
  if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
  fi

  if [[ "${1:-}" == "--" ]]; then
    shift
  fi

  local target_dir="${1:-}"
  local tmp_dir

  validate_target_dir "${target_dir}" || exit 1
  check_dependencies || exit 1
  require_non_root || exit 1

  tmp_dir=$(make_temp_dir "dupes")
  CURRENT_TMP_DIR="${tmp_dir}"
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  scan_file_sizes "${target_dir}" "${tmp_dir}"
  if [[ ! -s "${tmp_dir}/candidates.bin" ]]; then
    log_success "no duplicates found"
    exit 0
  fi

  hash_potential_duplicates "${tmp_dir}"
  if [[ ! -s "${tmp_dir}/dup_files.bin" ]]; then
    log_success "no exact duplicates found"
    exit 0
  fi

  display_duplicates_and_collect_deletions "${tmp_dir}"
  confirm_and_delete "${tmp_dir}/to_delete.bin"

  rm -rf -- "${tmp_dir}"
  CURRENT_TMP_DIR=""
  trap - EXIT INT TERM
}

main "$@"
