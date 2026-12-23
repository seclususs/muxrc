#!/data/data/com.termux/files/usr/bin/bash

######################
# Network Domain Setup
######################

_net_init_dir="$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")"
_repo_dir="$(dirname "$(dirname "${_net_init_dir}")")"
export MUXRC_DIR="${MUXRC_DIR:-${_repo_dir}}"

# shellcheck source=../../sh/init.sh
source "${MUXRC_DIR}/sh/init.sh"

restore_home_owner() {
  local target_path="${1:-}"
  if [[ -z "${target_path}" || "$(id -u)" -ne 0 || -z "${HOME:-}" ]]; then
    return 0
  fi

  local home_owner=""
  home_owner=$(stat -c '%u:%g' "${HOME}" 2> /dev/null || true)
  if [[ -z "${home_owner}" || "${home_owner}" == "0:0" ]]; then
    return 0
  fi

  local real_home="" real_target=""
  real_home=$(realpath "${HOME}" 2> /dev/null || printf '%s\n' "${HOME}")
  real_target=$(realpath -m "${target_path}" 2> /dev/null || printf '%s\n' "${target_path}")

  case "${real_target}" in
    /sdcard | /sdcard/* | /storage/*) return 0 ;;
  esac

  if [[ "${real_target}" != "${real_home}"/* ]]; then
    return 0
  fi

  if [[ -e "${target_path}" ]]; then
    chown "${home_owner}" "${target_path}" 2> /dev/null || true
  fi

  local cur_dir=""
  cur_dir=$(dirname "${real_target}")
  while [[ "${cur_dir}" == "${real_home}"/* && "${cur_dir}" != "${real_home}" ]]; do
    if [[ -d "${cur_dir}" && "$(stat -c '%u' "${cur_dir}" 2> /dev/null || echo 0)" -eq 0 ]]; then
      chown "${home_owner}" "${cur_dir}" 2> /dev/null || true
    fi
    cur_dir=$(dirname "${cur_dir}")
  done
}

is_tor_port_open() {
  local port="${1:-9050}"
  if (exec 3<> "/dev/tcp/127.0.0.1/${port}") 2> /dev/null; then
    return 0
  fi
  if command -v ss > /dev/null 2>&1; then
    ss -H -lnt "sport = :${port}" 2> /dev/null | grep -q . && return 0
  fi
  return 1
}

is_tor_route_running() {
  local opsec_dir="${1:-${XDG_CACHE_HOME:-${HOME}/.cache}/muxrc/run}"
  [[ -f "${opsec_dir}/route.state" ]] || return 1
  is_tor_port_open 9050 || is_tor_port_open 9040
}

ensure_tor_ready() {
  local opsec_dir="${XDG_CACHE_HOME:-${HOME}/.cache}/muxrc/run"
  local pid_file="${opsec_dir}/tor.pid"
  local tor_script="${MUXRC_DIR}/bash/net/tor.sh"
  local tpid=""

  if is_tor_route_running "${opsec_dir}"; then
    return 0
  fi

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
