#!/data/data/com.termux/files/usr/bin/bash

######################
# Network Domain Setup
######################

_net_init_dir="$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")"
_repo_dir="$(dirname "$(dirname "${_net_init_dir}")")"
export MUXRC_DIR="${MUXRC_DIR:-${_repo_dir}}"

# shellcheck source=../../sh/init.sh
source "${MUXRC_DIR}/sh/init.sh"

run_as_root() {
  if [[ "${EUID}" -eq 0 ]]; then
    "$@"
  elif command -v sudo > /dev/null 2>&1; then
    sudo "$@"
  elif command -v su > /dev/null 2>&1 && su -c true 2> /dev/null; then
    su -c "$*"
  else
    log_error "root required"
    return 1
  fi
}

ensure_tor_ready() {
  local opsec_dir="${XDG_CACHE_HOME:-${HOME}/.cache}/muxrc/run"
  local pid_file="${opsec_dir}/tor.pid"
  local tor_script="${MUXRC_DIR}/bash/net/tor.sh"
  local tpid=""

  if [[ -f "${pid_file}" ]]; then
    tpid=$(tr -d ' \n' < "${pid_file}" 2> /dev/null || true)
    if [[ -n "${tpid}" && "${tpid}" =~ ^[0-9]+$ ]] && kill -0 "${tpid}" 2> /dev/null; then
      return 0
    fi
  fi

  if [[ ! -f "${tor_script}" ]]; then
    log_error "tor script not found"
    return 1
  fi

  bash "${tor_script}" start
}

get_tor_proxychains_conf() {
  printf '%s\n' "${XDG_CACHE_HOME:-${HOME}/.cache}/muxrc/run/proxychains.conf"
}

run_via_tor() {
  require_cmd proxychains4 || return 1
  ensure_tor_ready || return 1

  local run_pconf=""
  run_pconf=$(get_tor_proxychains_conf)
  if [[ -f "${run_pconf}" ]]; then
    proxychains4 -f "${run_pconf}" -q "$@"
  else
    proxychains4 -q "$@"
  fi
}

unset _net_init_dir _repo_dir
