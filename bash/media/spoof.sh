#!/data/data/com.termux/files/usr/bin/bash

##############
# EXIF Spoofer
##############
set -euo pipefail

source "$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")/init.sh"

check_dependencies() {
  require_cmd exiftool jq find
}

get_preset_dirs() {
  local user_presets="${XDG_CONFIG_HOME:-${HOME}/.config}/muxrc/presets"
  # shellcheck disable=SC2154
  local repo_presets="${MUXRC_DIR}/assets/presets"
  printf '%s\n%s\n' "${user_presets}" "${repo_presets}"
}

list_preset_files() {
  local -A seen=()
  local dir="" p="" bname=""

  while IFS= read -r dir; do
    [[ -d "${dir}" ]] || continue
    for p in "${dir}"/*.json; do
      if [[ -f "${p}" ]]; then
        bname="$(basename -- "${p}")"
        if [[ -z "${seen[${bname}]:-}" ]]; then
          seen["${bname}"]=1
          printf '%s\n' "${p}"
        fi
      fi
    done
  done < <(get_preset_dirs)
}

usage() {
  echo "usage: media spoof [preset] <target>"
  echo ""
  echo "strip metadata and inject decoy exif."
  echo "omitting preset picks a random template."
  echo ""
  echo "presets:"

  local -a names=()
  local p=""
  while IFS= read -r p; do
    [[ -n "${p}" ]] && names+=("$(basename -- "${p%.json}")")
  done < <(list_preset_files)

  if [[ ${#names[@]} -eq 0 ]]; then
    echo "  (none)"
    return 0
  fi

  printf '  %s\n' "${names[@]}" | LC_ALL=C sort
}

resolve_preset() {
  local preset_input="${1:-}"
  local clean_name="${preset_input%.json}"
  local dir=""

  if [[ -f "${preset_input}" ]]; then
    printf "%s\n" "${preset_input}"
    return 0
  fi

  while IFS= read -r dir; do
    if [[ -f "${dir}/${clean_name}.json" ]]; then
      printf "%s\n" "${dir}/${clean_name}.json"
      return 0
    fi
  done < <(get_preset_dirs)

  log_error "preset not found: ${preset_input}"
  return 1
}

select_random_preset() {
  local -a candidates=()
  local p=""

  while IFS= read -r p; do
    [[ -n "${p}" ]] && candidates+=("${p}")
  done < <(list_preset_files)

  if [[ ${#candidates[@]} -eq 0 ]]; then
    log_error "no presets found"
    return 1
  fi

  local rand_idx=$((RANDOM % ${#candidates[@]}))
  printf "%s\n" "${candidates[rand_idx]}"
}

execute_spoof() {
  local preset_file="${1:-}"
  local target_path="${2:-}"

  if [[ -z "${preset_file}" || -z "${target_path}" ]]; then
    log_error "missing spoof parameters"
    return 1
  fi

  local msg_target
  local key
  local val
  local -a args=()

  if [[ -d "${target_path}" ]]; then
    if [[ ! -w "${target_path}" ]]; then
      log_error "dir not writable: ${target_path}"
      return 1
    fi

    local find_target="${target_path}"
    [[ "${find_target}" == -* ]] && find_target="./${find_target}"
    local file_count=0
    if ! file_count=$(find "${find_target}" -maxdepth 1 -type f -print0 2> /dev/null | tr -dc '\0' | wc -c); then
      log_error "failed to list files"
      return 1
    fi

    if [[ "${file_count}" -eq 0 ]]; then
      log_info "no files found in '${target_path}'"
      return 0
    fi

    if ! prompt_confirm "inject ${file_count} files?" "N"; then
      log_warn "aborted"
      return 1
    fi

    msg_target="dir $(basename -- "${target_path}")"
  elif [[ -f "${target_path}" ]]; then
    validate_file_writable "${target_path}" || return 1
    msg_target="file $(basename -- "${target_path}")"
  else
    log_error "unsupported target: ${target_path}"
    return 1
  fi

  while IFS="=" read -r key val; do
    if [[ ! "${key}" =~ ^[A-Za-z0-9_]+$ ]]; then
      log_warn "invalid key: ${key}"
      continue
    fi
    args+=("-${key}=${val}")
  done < <(jq -r 'to_entries | .[] | "\(.key)=\(.value)"' "${preset_file}")

  if [[ ${#args[@]} -eq 0 ]]; then
    log_error "no valid keys in preset"
    return 1
  fi

  trap 'cleanup_spinner' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  start_spinner "injecting decoy into ${msg_target}"
  if exiftool -overwrite_original_in_place -all= "${args[@]}" -- "${target_path}" > /dev/null 2>&1; then
    stop_spinner "success" "decoy injected"
    trap - EXIT INT TERM
    return 0
  else
    stop_spinner "error" "decoy injection failed"
    trap - EXIT INT TERM
    return 1
  fi
}

main() {
  if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
  fi

  local preset_file=""
  local target_path=""

  if [[ $# -eq 1 ]]; then
    target_path="$1"
  elif [[ $# -ge 2 ]]; then
    preset_file=$(resolve_preset "$1") || exit 1
    target_path="$2"
  else
    log_error "usage: media spoof [pre] <target>"
    exit 1
  fi

  validate_target_readable "${target_path}" || exit 1

  if [[ -z "${preset_file}" ]]; then
    preset_file=$(select_random_preset) || exit 1
    local p_name
    p_name="$(basename -- "${preset_file%.json}")"
    log_info "using random template: ${p_name}"
  fi

  check_dependencies || exit 1
  require_non_root || exit 1

  execute_spoof "${preset_file}" "${target_path}"
}

main "$@"
