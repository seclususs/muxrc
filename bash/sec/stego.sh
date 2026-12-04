#!/data/data/com.termux/files/usr/bin/bash

#####################
# Steganography Vault
#####################
set -euo pipefail

source "$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")/init.sh"

check_dependencies() {
  require_cmd steghide
}

usage() {
  echo "usage: sec stego"
  echo "interactive tool to hide or extract secret"
  echo "payload in cover images using steghide."
}

prompt_passphrase_confirmed() {
  local pass=""
  prompt_secret_confirmed "passphrase" pass || return 1
  echo "${pass}"
  return 0
}

embed_data() {
  local opsec_dir="${1:-}"

  if [[ -z "${opsec_dir}" ]]; then
    log_error "missing opsec directory parameter"
    return 1
  fi

  local cover=""
  local embed_opt=""
  local embed_file=""
  local secret_text=""
  local pass=""

  log_prompt "path to cover image: "
  read -r cover
  if [[ ! -f "${cover}" ]]; then
    log_error "cover image not found"
    return 1
  fi

  log_info "what to embed?"
  log_info "1) text string"
  log_info "2) file"
  log_prompt "select [1/2]: "
  read -r embed_opt

  if [[ "${embed_opt}" == "1" ]]; then
    embed_file=$(mktemp "${opsec_dir}/secret-payload.XXXXXX" 2> /dev/null || mktemp "${TMPDIR:-/tmp}/secret-payload.XXXXXX")
    trap 'shred_file "${embed_file}" 1; cleanup_spinner' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    log_prompt "text to hide: "
    read -r secret_text
    chmod 600 "${embed_file}"
    printf '%s\n' "${secret_text}" > "${embed_file}"
  elif [[ "${embed_opt}" == "2" ]]; then
    log_prompt "path to file to hide: "
    read -r embed_file
    if [[ ! -f "${embed_file}" ]]; then
      log_error "file to embed not found"
      return 1
    fi
  else
    log_error "invalid option"
    return 1
  fi

  if ! pass=$(prompt_passphrase_confirmed); then
    if [[ "${embed_opt}" == "1" && -f "${embed_file}" ]]; then
      shred_file "${embed_file}" 1
      trap - EXIT INT TERM
    fi
    return 1
  fi

  trap '[[ "${embed_opt}" == "1" && -f "${embed_file}" ]] && shred_file "${embed_file}" 1; cleanup_spinner' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  start_spinner "embedding data"
  local embed_success=0
  if steghide embed -ef "${embed_file}" -cf "${cover}" -p "${pass}" > /dev/null 2>&1; then
    stop_spinner "success" "embedded into $(basename "${cover}")"
    embed_success=1
  else
    stop_spinner "error" "steghide failed"
  fi
  trap - EXIT INT TERM

  if [[ "${embed_opt}" == "1" && -f "${embed_file}" ]]; then
    shred_file "${embed_file}" 1
  fi

  [[ ${embed_success} -eq 1 ]] || return 1
}

extract_data() {
  local extract_dir="${1:-}"

  if [[ -z "${extract_dir}" ]]; then
    log_error "missing extraction directory"
    return 1
  fi

  local stego_img=""
  local stego_img_abs=""
  local pass=""

  log_prompt "path to stego-image: "
  read -r stego_img
  if [[ ! -f "${stego_img}" ]]; then
    log_error "stego-image not found"
    return 1
  fi

  stego_img_abs=$(realpath "${stego_img}")

  log_prompt "decryption passphrase: "
  read -r -s pass
  echo >&2
  if [[ -z "${pass}" ]]; then
    log_error "passphrase cannot be empty"
    return 1
  fi

  trap 'cleanup_spinner' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  start_spinner "extracting data"
  local extract_success=0
  pushd "${extract_dir}" > /dev/null
  if steghide extract -sf "${stego_img_abs}" -f -p "${pass}" > /dev/null 2>&1; then
    stop_spinner "success" "extracted to ${extract_dir}"
    extract_success=1
  else
    stop_spinner "error" "extraction failed"
  fi
  popd > /dev/null
  trap - EXIT INT TERM

  [[ ${extract_success} -eq 1 ]] || return 1
}

main() {
  if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
  fi

  local cache_dir="${XDG_CACHE_HOME:-${HOME}/.cache}/muxrc"
  local opsec_dir="${cache_dir}/run"
  local extract_dir="${HOME}/muxrc-out/extracted"
  local opt=""

  check_dependencies || exit 1
  require_non_root || exit 1

  mkdir -p "${opsec_dir}"
  mkdir -p "${extract_dir}"

  log_info "steganography vault"
  log_info "1) embed data"
  log_info "2) extract data"
  log_info "0) exit"
  log_prompt "select [1/2/0]: "
  read -r opt

  if [[ "${opt}" == "1" ]]; then
    embed_data "${opsec_dir}"
  elif [[ "${opt}" == "2" ]]; then
    extract_data "${extract_dir}"
  elif [[ "${opt}" == "0" ]]; then
    log_warn "aborted"
    exit 0
  else
    log_error "invalid option"
    exit 1
  fi
}

main "$@"
