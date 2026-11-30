#!/data/data/com.termux/files/usr/bin/bash

########################
# Packet Capture Sniffer
########################
set -euo pipefail

source "$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")/init.sh"

_SNIFF_WRITE_FILE=""

cleanup() {
  if [[ -n "${_SNIFF_WRITE_FILE:-}" && "$(id -u)" -eq 0 ]]; then
    local home_owner=""
    home_owner=$(stat -c '%u:%g' "${HOME}" 2> /dev/null || true)
    if [[ -n "${home_owner}" && "${home_owner}" != "0:0" ]]; then
      local real_out="" out_dir=""
      real_out=$(realpath "${_SNIFF_WRITE_FILE}" 2> /dev/null || printf '%s\n' "${_SNIFF_WRITE_FILE}")
      case "${real_out}" in
        /sdcard | /sdcard/* | /storage/*) ;;
        *)
          local real_home=""
          real_home=$(realpath "${HOME}" 2> /dev/null || printf '%s\n' "${HOME}")
          [[ -f "${_SNIFF_WRITE_FILE}" ]] && chown "${home_owner}" "${_SNIFF_WRITE_FILE}" 2> /dev/null || true
          out_dir=$(dirname "${real_out}")
          if [[ "${out_dir}" == "${real_home}"/* && -d "${out_dir}" ]] && [[ "$(stat -c '%u' "${out_dir}" 2> /dev/null || echo 0)" -eq 0 ]]; then
            chown "${home_owner}" "${out_dir}" 2> /dev/null || true
          fi
          if [[ -d "${HOME}/muxrc-out" ]] && [[ "$(stat -c '%u' "${HOME}/muxrc-out" 2> /dev/null || echo 0)" -eq 0 ]]; then
            chown "${home_owner}" "${HOME}/muxrc-out" 2> /dev/null || true
          fi
          ;;
      esac
    fi
  fi
}

check_dependencies() {
  require_cmd tcpdump
}

usage() {
  echo "usage: net sniff [options]"
  echo ""
  echo "capture live packets or read a pcap file."
  echo ""
  echo "options:"
  echo "  -i, --iface <if>   interface (default: auto)"
  echo "  -c, --count <n>    stop after n packets"
  echo "  -p, --port <p>     filter by port (1-65535)"
  echo "  -f, --filter <e>   custom bpf filter"
  echo "  -w, --write [f]    save capture to pcap file"
  echo "  -r, --read <file>  read packets from pcap"
  echo "  -v, --verbose      verbose output (-vv)"
}

validate_port() {
  local port="${1:-}"
  if [[ ! "${port}" =~ ^[0-9]+$ ]] || ((10#${port} < 1 || 10#${port} > 65535)); then
    log_error "invalid port (1-65535)"
    return 1
  fi
  return 0
}

validate_count() {
  local count="${1:-}"
  if [[ ! "${count}" =~ ^[1-9][0-9]*$ ]]; then
    log_error "invalid packet count"
    return 1
  fi
  return 0
}

build_default_pcap_path() {
  local out_dir="${HOME}/muxrc-out/captures"
  printf '%s/sniff_%s.pcap\n' "${out_dir}" "$(date +%Y%m%d_%H%M%S)"
}

main() {
  local iface=""
  local iface_set=0
  local count=""
  local port_num=""
  local filter_expr=""
  local write_file=""
  local write_set=0
  local read_file=""
  local verbose=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -h | --help)
        usage
        exit 0
        ;;
      -i | --iface)
        shift
        if [[ $# -eq 0 ]]; then
          log_error "missing interface value"
          exit 1
        fi
        iface="$1"
        iface_set=1
        ;;
      --iface=*)
        iface="${1#*=}"
        iface_set=1
        ;;
      -c | --count)
        shift
        if [[ $# -eq 0 ]]; then
          log_error "missing count value"
          exit 1
        fi
        count="$1"
        ;;
      --count=*)
        count="${1#*=}"
        ;;
      -p | --port)
        shift
        if [[ $# -eq 0 ]]; then
          log_error "missing port value"
          exit 1
        fi
        port_num="$1"
        ;;
      --port=*)
        port_num="${1#*=}"
        ;;
      -f | --filter)
        shift
        if [[ $# -eq 0 ]]; then
          log_error "missing filter value"
          exit 1
        fi
        filter_expr="$1"
        ;;
      --filter=*)
        filter_expr="${1#*=}"
        ;;
      -w | --write)
        write_set=1
        if [[ $# -gt 1 && "$2" != -* ]]; then
          shift
          write_file="$1"
        else
          write_file=$(build_default_pcap_path)
        fi
        ;;
      --write=*)
        write_set=1
        write_file="${1#*=}"
        if [[ -z "${write_file}" ]]; then
          write_file=$(build_default_pcap_path)
        fi
        ;;
      -r | --read)
        shift
        if [[ $# -eq 0 ]]; then
          log_error "missing pcap file path"
          exit 1
        fi
        read_file="$1"
        ;;
      --read=*)
        read_file="${1#*=}"
        ;;
      -v | --verbose)
        verbose=1
        ;;
      -*)
        log_error "unknown option: $1 (see -h)"
        exit 1
        ;;
      *)
        log_error "unexpected argument: $1"
        exit 1
        ;;
    esac
    shift
  done

  if [[ -n "${read_file}" ]] && ((write_set == 1 || iface_set == 1)); then
    log_error "cannot mix --read with capture"
    exit 1
  fi

  if [[ -n "${count}" ]]; then
    validate_count "${count}" || exit 1
  fi

  if [[ -n "${port_num}" ]]; then
    validate_port "${port_num}" || exit 1
  fi

  if [[ "${filter_expr}" == -* ]]; then
    log_error "invalid bpf filter"
    exit 1
  fi

  check_dependencies || exit 1
  require_root || exit 1

  local -a td_args=("-nn")
  if ((verbose == 1)); then
    td_args+=("-vv")
  fi
  if [[ -n "${count}" ]]; then
    td_args+=("-c" "${count}")
  fi

  if [[ -n "${read_file}" ]]; then
    validate_file_readable "${read_file}" || exit 1
    td_args+=("-r" "${read_file}")
  else
    if [[ "${iface}" != "any" ]]; then
      iface=$(detect_interface "${iface}") || exit 1
    fi
    td_args+=("-i" "${iface}")

    if ((write_set == 1)); then
      mkdir -p "$(dirname "${write_file}")"
      _SNIFF_WRITE_FILE="${write_file}"
      trap cleanup EXIT
      trap 'exit 130' INT
      trap 'exit 143' TERM
      log_info "capture path:"
      printf '%s\n' "${write_file}" >&2
      td_args+=("-w" "${write_file}")
    else
      td_args+=("-l")
    fi
  fi

  if [[ -n "${port_num}" && -n "${filter_expr}" ]]; then
    td_args+=("(${filter_expr}) and port ${port_num}")
  elif [[ -n "${port_num}" ]]; then
    td_args+=("port" "${port_num}")
  elif [[ -n "${filter_expr}" ]]; then
    td_args+=("${filter_expr}")
  fi

  tcpdump "${td_args[@]}"
}

main "$@"
