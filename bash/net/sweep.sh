#!/data/data/com.termux/files/usr/bin/bash

###########################
# Local Network ARP Sweeper
###########################
set -euo pipefail

source "$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")/init.sh"

check_dependencies() {
  require_cmd nmap awk jq
}

validate_cidr() {
  local target_cidr="${1:-}"
  local cidr_regex='^([0-9]{1,3}\.){3}[0-9]{1,3}/([0-9]|[1-2][0-9]|3[0-2])$'

  if [[ -z "${target_cidr}" ]]; then
    log_error "usage: net sweep [cidr] (see -h)"
    return 1
  fi

  if [[ ! "${target_cidr}" =~ ${cidr_regex} ]]; then
    log_error "invalid cidr: ${target_cidr}"
    return 1
  fi

  local ip_part="${target_cidr%/*}"
  local octet=""
  local IFS='.'
  for octet in ${ip_part}; do
    if ((10#${octet} > 255)); then
      log_error "invalid cidr: ${target_cidr}"
      return 1
    fi
  done

  return 0
}

usage() {
  echo "usage: net sweep [cidr]"
  echo "scan active hosts in local arp subnet."
  echo "auto-detects subnet if cidr is omitted."
}

execute_arp_sweep() {
  local target_cidr="${1}"

  log_info "target: ${target_cidr}"

  local scan_out
  scan_out=$(mktemp "${TMPDIR:-/data/data/com.termux/files/usr/tmp}/sweep.XXXXXX" 2> /dev/null || mktemp)

  trap 'cleanup_spinner; rm -f "${scan_out}" 2> /dev/null' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  local rc=0
  start_spinner "sweeping subnet"
  nmap -sn -n --noninteractive "${target_cidr}" > "${scan_out}" 2>&1 || rc=$?

  if ((rc != 0)); then
    stop_spinner "error" "sweep failed"
    cat "${scan_out}" >&2
    rm -f "${scan_out}" 2> /dev/null || true
    trap - EXIT INT TERM
    return "${rc}"
  fi

  cleanup_spinner

  printf "%-15s | %-17s | %s\n" "ip" "mac" "vendor (host)"

  awk '
function flush_host() {
    if (ip != "") {
        if (mac == "") {
            mac = "<unknown>"
            vendor = "(local)"
        }
        if (host != "") {
            printf "%-15s | %-17s | %s (%s)\n", ip, mac, vendor, host
        } else {
            printf "%-15s | %-17s | %s\n", ip, mac, vendor
        }
    }
    ip = ""; host = ""; mac = ""; vendor = ""
}

/^Nmap scan report for/ {
    flush_host()
    ip = $5
    if (ip ~ /\(/) {
        ip = substr(ip, 2, length(ip)-2)
        host = ""
    } else {
        host = ""
        if (NF == 6) {
            host = $5
            ip = substr($6, 2, length($6)-2)
        }
    }
}
/^MAC Address:/ {
    mac = $3
    vendor = ""
    for(i=4; i<=NF; i++) {
        vendor = vendor $i " "
    }

    gsub(/^\(|\) $/, "", vendor)
}
END {
    flush_host()
}' "${scan_out}"

  rm -f "${scan_out}" 2> /dev/null || true
  trap - EXIT INT TERM

  log_success "sweep complete"
}

main() {
  local arg=""
  for arg in "$@"; do
    if [[ "${arg}" == "-h" || "${arg}" == "--help" ]]; then
      usage
      exit 0
    fi
  done

  if [[ $# -gt 1 ]]; then
    log_error "unexpected argument: $2"
    exit 1
  fi

  if [[ "${1:-}" == -* ]]; then
    log_error "unknown option: $1 (see -h)"
    exit 1
  fi

  check_dependencies || exit 1
  require_root || exit 1

  local cidr="${1:-}"

  if [[ -z "${cidr}" ]] && command -v ip > /dev/null 2>&1; then
    local iface=""
    iface=$(detect_interface 2> /dev/null || true)
    if [[ -n "${iface}" ]]; then
      cidr=$(ip -4 route show dev "${iface}" 2> /dev/null | awk '$1 ~ /\// && $1 != "default" {print $1; exit}' || true)
    fi
    if [[ -z "${cidr}" ]]; then
      cidr=$(ip -4 route show 2> /dev/null | grep -v 'default' | grep -vE 'dev (lo|tun|tap|wg|dummy|tailscale)' | awk '$1 ~ /\// {print $1; exit}' || true)
    fi
  fi

  if [[ -z "${cidr}" ]] && command -v termux-wifi-connectioninfo > /dev/null 2>&1; then
    local wifi_ip
    wifi_ip=$(termux-wifi-connectioninfo 2> /dev/null | jq -r '.ip // empty' 2> /dev/null || true)
    if [[ -n "${wifi_ip}" && "${wifi_ip}" != "null" && "${wifi_ip}" != "0.0.0.0" ]]; then
      cidr="${wifi_ip%.*}.0/24"
    fi
  fi

  if [[ -z "${cidr}" ]]; then
    log_error "subnet not detected"
    exit 1
  fi

  validate_cidr "${cidr}" || exit 1
  execute_arp_sweep "${cidr}"
}

main "$@"
