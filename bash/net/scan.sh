#!/data/data/com.termux/files/usr/bin/bash

#####################
# Port & Service Scan
#####################
set -euo pipefail

source "$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")/init.sh"

CURRENT_SCAN_OUT=""

cleanup() {
  cleanup_spinner
  if [[ -n "${CURRENT_SCAN_OUT:-}" && -f "${CURRENT_SCAN_OUT}" ]]; then
    rm -f -- "${CURRENT_SCAN_OUT}" 2> /dev/null || true
  fi
}

check_dependencies() {
  local tor_mode="${1:-0}"
  require_cmd nmap || return 1
  if ((tor_mode == 1)); then
    require_cmd proxychains4 || return 1
  fi
  return 0
}

usage() {
  echo "usage: net scan [options] <target>"
  echo ""
  echo "scan open ports and service versions."
  echo ""
  echo "options:"
  echo "  -f, --full         all 65535 tcp ports (-p-)"
  echo "  -p, --ports <p>    custom ports (e.g. 22,80)"
  echo "  -s, --scripts      default nse scripts (-sC)"
  echo "  -Pn, --pn          skip host discovery (-Pn)"
  echo "  --tor              route via tor (-sT -Pn)"
}

validate_ports_spec() {
  local spec="${1:-}"
  if [[ ! "${spec}" =~ ^[0-9]+([-,][0-9]+)*$ ]]; then
    log_error "invalid port specification"
    return 1
  fi

  local part="" start="" end=""
  local IFS=','
  for part in ${spec}; do
    if [[ "${part}" == *-* ]]; then
      start="${part%-*}"
      end="${part#*-}"
      if [[ "${start}" == *-* ]] || ((10#${start} < 1 || 10#${end} > 65535 || 10#${start} > 10#${end})); then
        log_error "invalid port range"
        return 1
      fi
    elif ((10#${part} < 1 || 10#${part} > 65535)); then
      log_error "port out of range (1-65535)"
      return 1
    fi
  done
  return 0
}

validate_target() {
  local target="${1:-}"
  if [[ -z "${target}" || "${target}" == -* ]]; then
    log_error "invalid target host"
    return 1
  fi
  if [[ ! "${target}" =~ ^[A-Za-z0-9.:/_-]+$ ]]; then
    log_error "invalid characters in target"
    return 1
  fi
  return 0
}

execute_scan() {
  local target="${1}"
  local full_mode="${2}"
  local scripts_mode="${3}"
  local tor_mode="${4}"
  local ports_spec="${5}"
  local pn_mode="${6:-0}"

  local -a nmap_args=("--noninteractive")
  if [[ "${target}" == *:* ]]; then
    nmap_args+=("-6")
  fi

  nmap_args+=("-sT")
  if ((tor_mode == 1 || pn_mode == 1)); then
    nmap_args+=("-Pn")
  fi

  nmap_args+=("-sV")
  if ((scripts_mode == 1)); then
    nmap_args+=("-sC")
  fi

  if ((full_mode == 1)); then
    nmap_args+=("-p-")
  elif [[ -n "${ports_spec}" ]]; then
    nmap_args+=("-p" "${ports_spec}")
  elif ((tor_mode == 1)); then
    nmap_args+=("--top-ports" "100")
  fi

  nmap_args+=("${target}")

  local scan_out=""
  scan_out=$(make_temp_file "scan")
  CURRENT_SCAN_OUT="${scan_out}"
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  local rc=0
  if ((tor_mode == 1)); then
    ensure_tor_ready || return 1
    start_spinner "scanning via tor"
    run_via_tor nmap "${nmap_args[@]}" > "${scan_out}" 2>&1 || rc=$?
  else
    start_spinner "scanning target"
    nmap "${nmap_args[@]}" > "${scan_out}" 2>&1 || rc=$?
  fi

  if ((rc == 0)); then
    stop_spinner "success" "scan complete"
    cat "${scan_out}"
  else
    stop_spinner "error" "scan failed"
    cat "${scan_out}" >&2
  fi

  rm -f -- "${scan_out}" 2> /dev/null || true
  CURRENT_SCAN_OUT=""
  trap - EXIT INT TERM
  return "${rc}"
}

main() {
  local full_mode=0
  local scripts_mode=0
  local tor_mode=0
  local pn_mode=0
  local ports_spec=""
  local target=""
  local stop_opts=0

  while [[ $# -gt 0 ]]; do
    if ((stop_opts == 0)); then
      case "$1" in
        -h | --help)
          usage
          exit 0
          ;;
        -f | --full)
          full_mode=1
          ;;
        -s | --scripts)
          scripts_mode=1
          ;;
        -Pn | --pn)
          pn_mode=1
          ;;
        --tor)
          tor_mode=1
          ;;
        -p | --ports)
          shift
          if [[ $# -eq 0 ]]; then
            log_error "missing ports value"
            exit 1
          fi
          ports_spec="$1"
          ;;
        --ports=*)
          ports_spec="${1#*=}"
          ;;
        --)
          stop_opts=1
          ;;
        -*)
          log_error "unknown option: $1 (see -h)"
          exit 1
          ;;
        *)
          if [[ -z "${target}" ]]; then
            target="$1"
          else
            log_error "unexpected argument: $1"
            exit 1
          fi
          ;;
      esac
    else
      if [[ -z "${target}" ]]; then
        target="$1"
      else
        log_error "unexpected argument: $1"
        exit 1
      fi
    fi
    shift
  done

  if [[ -z "${target}" ]]; then
    log_error "usage: net scan [opts] <target>"
    exit 1
  fi

  if ((full_mode == 1)) && [[ -n "${ports_spec}" ]]; then
    log_error "cannot mix --full and --ports"
    exit 1
  fi

  if [[ -n "${ports_spec}" ]]; then
    validate_ports_spec "${ports_spec}" || exit 1
  fi

  validate_target "${target}" || exit 1
  check_dependencies "${tor_mode}" || exit 1
  require_non_root || exit 1
  execute_scan "${target}" "${full_mode}" "${scripts_mode}" "${tor_mode}" "${ports_spec}" "${pn_mode}"
}

main "$@"
