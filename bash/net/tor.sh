#!/data/data/com.termux/files/usr/bin/bash

#################
# Tor OpSec Setup
#################
set -euo pipefail

source "$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")/init.sh"

readonly TOR_ROUTE_GID=9050
readonly TOR_SOCKS_PORT=9050
readonly TOR_TRANS_PORT=9040
readonly TOR_DNS_PORT=5353
readonly TOR_VIRT_NET="10.192.0.0/10"
readonly TOR_NAT_CHAIN="MUXRC_TOR_NAT"
readonly TOR_OUT_CHAIN="MUXRC_TOR_OUT"
readonly TOR_OUT6_CHAIN="MUXRC_TOR_OUT6"

get_iptables_bin() {
  if command -v iptables > /dev/null 2>&1; then
    command -v iptables
  elif [[ -x /system/bin/iptables ]]; then
    printf '%s\n' "/system/bin/iptables"
  fi
}

get_ip6tables_bin() {
  if command -v ip6tables > /dev/null 2>&1; then
    command -v ip6tables
  elif [[ -x /system/bin/ip6tables ]]; then
    printf '%s\n' "/system/bin/ip6tables"
  fi
}

get_termux_owner() {
  local owner=""
  if [[ -n "${HOME:-}" && -d "${HOME}" ]]; then
    owner=$(stat -c '%u:%g' "${HOME}" 2> /dev/null || true)
  fi
  if [[ -z "${owner}" || "${owner}" == "0:0" ]]; then
    local pfx="${PREFIX:-/data/data/com.termux/files/usr}"
    owner=$(stat -c '%u:%g' "${pfx}" 2> /dev/null || true)
  fi
  if [[ ! "${owner}" =~ ^[0-9]+:[0-9]+$ || "${owner%%:*}" -eq 0 ]]; then
    log_error "failed to resolve termux uid"
    return 1
  fi
  printf '%s\n' "${owner}"
}

get_pid_gid() {
  local pid="${1:-}"
  if [[ -z "${pid}" || ! "${pid}" =~ ^[0-9]+$ || ! -r "/proc/${pid}/status" ]]; then
    return 1
  fi
  awk '/^Gid:/ {print $2; exit}' "/proc/${pid}/status" 2> /dev/null
}

is_nat_rule_active() {
  local ipt=""
  ipt=$(get_iptables_bin)
  [[ -n "${ipt}" ]] && "${ipt}" -w 5 -t nat -C OUTPUT -j "${TOR_NAT_CHAIN}" 2> /dev/null
}

is_filter_rule_active() {
  local ipt=""
  ipt=$(get_iptables_bin)
  [[ -n "${ipt}" ]] && "${ipt}" -w 5 -t filter -C OUTPUT -j "${TOR_OUT_CHAIN}" 2> /dev/null
}

is_route_rules_active() {
  is_nat_rule_active || is_filter_rule_active
}

is_ipv6_rule_active() {
  local ip6=""
  ip6=$(get_ip6tables_bin)
  [[ -n "${ip6}" ]] && "${ip6}" -w 5 -t filter -C OUTPUT -j "${TOR_OUT6_CHAIN}" 2> /dev/null
}

has_active_vpn_iface() {
  local dev_path="" name=""
  for dev_path in /sys/class/net/tun* /sys/class/net/wg* /sys/class/net/tailscale*; do
    [[ -d "${dev_path}" ]] && return 0
  done
  if command -v ip > /dev/null 2>&1; then
    name=$(ip -o link show 2> /dev/null | awk -F': ' '{print $2}' | grep -E '^(tun|wg|tailscale)' | head -n 1 || true)
    [[ -n "${name}" ]] && return 0
  fi
  return 1
}

teardown_route_rules() {
  local ipt="" ip6=""
  ipt=$(get_iptables_bin)
  ip6=$(get_ip6tables_bin)

  if [[ -n "${ipt}" ]]; then
    while "${ipt}" -w 5 -t nat -C OUTPUT -j "${TOR_NAT_CHAIN}" 2> /dev/null; do
      "${ipt}" -w 5 -t nat -D OUTPUT -j "${TOR_NAT_CHAIN}" 2> /dev/null || break
    done
    "${ipt}" -w 5 -t nat -F "${TOR_NAT_CHAIN}" 2> /dev/null || true
    "${ipt}" -w 5 -t nat -X "${TOR_NAT_CHAIN}" 2> /dev/null || true

    while "${ipt}" -w 5 -t filter -C OUTPUT -j "${TOR_OUT_CHAIN}" 2> /dev/null; do
      "${ipt}" -w 5 -t filter -D OUTPUT -j "${TOR_OUT_CHAIN}" 2> /dev/null || break
    done
    "${ipt}" -w 5 -t filter -F "${TOR_OUT_CHAIN}" 2> /dev/null || true
    "${ipt}" -w 5 -t filter -X "${TOR_OUT_CHAIN}" 2> /dev/null || true
  fi

  if [[ -n "${ip6}" ]]; then
    while "${ip6}" -w 5 -t filter -C OUTPUT -j "${TOR_OUT6_CHAIN}" 2> /dev/null; do
      "${ip6}" -w 5 -t filter -D OUTPUT -j "${TOR_OUT6_CHAIN}" 2> /dev/null || break
    done
    "${ip6}" -w 5 -t filter -F "${TOR_OUT6_CHAIN}" 2> /dev/null || true
    "${ip6}" -w 5 -t filter -X "${TOR_OUT6_CHAIN}" 2> /dev/null || true
  fi
}

apply_route_rules() {
  local ipt="" ip6=""
  ipt=$(get_iptables_bin)
  ip6=$(get_ip6tables_bin)

  if [[ -z "${ipt}" ]]; then
    log_error "missing iptables"
    return 1
  fi

  teardown_route_rules

  local failed=0
  local subnet=""

  # NAT order: Tor GID and lo first, DNS and .onion before LAN exemptions
  "${ipt}" -w 5 -t nat -N "${TOR_NAT_CHAIN}" 2> /dev/null || failed=1
  if ((failed == 0)); then
    "${ipt}" -w 5 -t nat -A "${TOR_NAT_CHAIN}" -m owner --gid-owner "${TOR_ROUTE_GID}" -j RETURN 2> /dev/null \
      && "${ipt}" -w 5 -t nat -A "${TOR_NAT_CHAIN}" -o lo -j RETURN 2> /dev/null \
      && "${ipt}" -w 5 -t nat -A "${TOR_NAT_CHAIN}" -d 127.0.0.0/8 -j RETURN 2> /dev/null \
      && "${ipt}" -w 5 -t nat -A "${TOR_NAT_CHAIN}" -p udp --dport 53 -j REDIRECT --to-ports "${TOR_DNS_PORT}" 2> /dev/null \
      && "${ipt}" -w 5 -t nat -A "${TOR_NAT_CHAIN}" -p tcp --dport 53 -j REDIRECT --to-ports "${TOR_TRANS_PORT}" 2> /dev/null \
      && "${ipt}" -w 5 -t nat -A "${TOR_NAT_CHAIN}" -d "${TOR_VIRT_NET}" -p tcp --syn -j REDIRECT --to-ports "${TOR_TRANS_PORT}" 2> /dev/null \
      || failed=1
  fi

  if ((failed == 0)); then
    for subnet in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 100.64.0.0/10 169.254.0.0/16 224.0.0.0/4 240.0.0.0/4; do
      if ! "${ipt}" -w 5 -t nat -A "${TOR_NAT_CHAIN}" -d "${subnet}" -j RETURN 2> /dev/null; then
        failed=1
        break
      fi
    done
  fi

  if ((failed == 0)); then
    "${ipt}" -w 5 -t nat -A "${TOR_NAT_CHAIN}" -p tcp --syn -j REDIRECT --to-ports "${TOR_TRANS_PORT}" 2> /dev/null || failed=1
  fi

  # Filter OUTPUT blocks non-lo DNS, UDP leaks, and pre-existing non-Tor TCP
  if ((failed == 0)); then
    "${ipt}" -w 5 -t filter -N "${TOR_OUT_CHAIN}" 2> /dev/null || failed=1
  fi

  if ((failed == 0)); then
    # REDIRECT in nat OUTPUT keeps pre-NAT oif in filter OUTPUT
    "${ipt}" -w 5 -t filter -A "${TOR_OUT_CHAIN}" -o lo -j ACCEPT 2> /dev/null \
      && "${ipt}" -w 5 -t filter -A "${TOR_OUT_CHAIN}" -d 127.0.0.0/8 -j ACCEPT 2> /dev/null \
      && "${ipt}" -w 5 -t filter -A "${TOR_OUT_CHAIN}" -m owner --gid-owner "${TOR_ROUTE_GID}" -j ACCEPT 2> /dev/null \
      && "${ipt}" -w 5 -t filter -A "${TOR_OUT_CHAIN}" -p udp --dport 53 -j DROP 2> /dev/null \
      && "${ipt}" -w 5 -t filter -A "${TOR_OUT_CHAIN}" -p tcp --dport 53 -j DROP 2> /dev/null \
      || failed=1
  fi

  if ((failed == 0)); then
    for subnet in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 100.64.0.0/10 169.254.0.0/16; do
      if ! "${ipt}" -w 5 -t filter -A "${TOR_OUT_CHAIN}" -d "${subnet}" -j ACCEPT 2> /dev/null; then
        failed=1
        break
      fi
    done
  fi

  if ((failed == 0)); then
    if ! "${ipt}" -w 5 -t filter -A "${TOR_OUT_CHAIN}" -p udp -j REJECT --reject-with icmp-port-unreachable 2> /dev/null; then
      "${ipt}" -w 5 -t filter -A "${TOR_OUT_CHAIN}" -p udp -j DROP 2> /dev/null || failed=1
    fi
  fi

  if ((failed == 0)); then
    "${ipt}" -w 5 -t filter -A "${TOR_OUT_CHAIN}" -j DROP 2> /dev/null || failed=1
  fi

  if ((failed == 0)) && [[ -n "${ip6}" ]]; then
    "${ip6}" -w 5 -t filter -N "${TOR_OUT6_CHAIN}" 2> /dev/null \
      && "${ip6}" -w 5 -t filter -A "${TOR_OUT6_CHAIN}" -o lo -j ACCEPT 2> /dev/null \
      || failed=1
    if ((failed == 0)); then
      if ! "${ip6}" -w 5 -t filter -A "${TOR_OUT6_CHAIN}" -j REJECT --reject-with icmp6-port-unreachable 2> /dev/null; then
        "${ip6}" -w 5 -t filter -A "${TOR_OUT6_CHAIN}" -j DROP 2> /dev/null || failed=1
      fi
    fi
    if ((failed == 0)); then
      "${ip6}" -w 5 -t filter -A "${TOR_OUT6_CHAIN}" -j DROP 2> /dev/null || failed=1
    fi
  fi

  if ((failed == 0)); then
    "${ipt}" -w 5 -t nat -I OUTPUT 1 -j "${TOR_NAT_CHAIN}" 2> /dev/null \
      && "${ipt}" -w 5 -t filter -I OUTPUT 1 -j "${TOR_OUT_CHAIN}" 2> /dev/null \
      || failed=1
  fi

  if ((failed == 0)) && [[ -n "${ip6}" ]]; then
    "${ip6}" -w 5 -t filter -I OUTPUT 1 -j "${TOR_OUT6_CHAIN}" 2> /dev/null || failed=1
  fi

  if ((failed != 0)); then
    teardown_route_rules
    return 1
  fi

  return 0
}

check_dependencies() {
  require_cmd tor
}

ensure_proxychains_config() {
  local cache_dir="${XDG_CACHE_HOME:-${HOME}/.cache}/muxrc"
  local opsec_dir="${1:-${cache_dir}/run}"
  local run_pconf="${opsec_dir}/proxychains.conf"
  local user_pconf_dir="${HOME}/.proxychains"
  local user_pconf="${user_pconf_dir}/proxychains.conf"

  mkdir -p "${opsec_dir}"
  cat << 'EOF' > "${run_pconf}"
strict_chain
proxy_dns
quiet_mode
remote_dns_subnet 224
tcp_read_time_out 15000
tcp_connect_time_out 8000

[ProxyList]
socks5 127.0.0.1 9050
EOF
  chmod 600 "${run_pconf}"

  if [[ ! -s "${user_pconf}" ]]; then
    mkdir -p "${user_pconf_dir}"
    cp "${run_pconf}" "${user_pconf}"
    chmod 600 "${user_pconf}"
  fi
}

get_tor_pid() {
  local pid_file="${1:-}"
  if [[ -z "${pid_file}" || ! -f "${pid_file}" || ! -r "${pid_file}" ]]; then
    return 1
  fi

  local tpid=""
  IFS= read -r tpid < "${pid_file}" || true
  tpid="${tpid#"${tpid%%[![:space:]]*}"}"
  tpid="${tpid%"${tpid##*[![:space:]]}"}"

  if [[ -n "${tpid}" && "${tpid}" =~ ^[0-9]+$ ]] && kill -0 "${tpid}" 2> /dev/null; then
    printf '%s\n' "${tpid}"
    return 0
  fi

  return 1
}

start_tor() {
  local opsec_dir="${1:-}"
  local torrc="${2:-}"
  local tor_data="${3:-}"
  local pid_file="${4:-}"

  if [[ -z "${opsec_dir}" || -z "${torrc}" || -z "${tor_data}" || -z "${pid_file}" ]]; then
    log_error "missing tor config params"
    return 1
  fi

  local managed_pid=""
  managed_pid=$(get_tor_pid "${pid_file}" || true)
  local existing_pid=""
  existing_pid=$(pgrep -x tor 2> /dev/null | head -n 1 || true)
  if [[ -n "${existing_pid}" ]]; then
    if [[ -n "${managed_pid}" ]] && [[ "${managed_pid}" == "${existing_pid}" ]]; then
      log_warn "tor running (pid ${existing_pid})"
      return 0
    else
      log_error "external tor running"
      return 1
    fi
  fi

  local tpid=""
  local i=0

  mkdir -p "${tor_data}"
  chmod 700 "${tor_data}"
  rm -f "${pid_file}" "${opsec_dir}/tor.log"

  ensure_proxychains_config "${opsec_dir}"

  cat << EOF > "${torrc}"
SocksPort 127.0.0.1:9050 IsolateDestAddr IsolateDestPort
DNSPort 127.0.0.1:5353
ClientOnly 1
PublishServerDescriptor 0
SafeLogging 1
WarnUnsafeSocks 1
TestSocks 1
Log notice file ${opsec_dir}/tor.log
DataDirectory ${tor_data}
PidFile ${pid_file}
EOF

  if ! tor --verify-config -f "${torrc}" > /dev/null 2>&1; then
    log_error "torrc syntax error"
    return 1
  fi

  tor -f "${torrc}" >> "${opsec_dir}/tor.log" 2>&1 &
  local bg_pid=$!

  trap 'cleanup_spinner' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  start_spinner "waiting for tor"

  for ((i = 0; i < 50; i++)); do
    tpid=$(get_tor_pid "${pid_file}" || true)
    if [[ -n "${tpid}" ]]; then
      break
    fi
    if ! kill -0 "${bg_pid}" 2> /dev/null; then
      break
    fi
    sleep 0.1
  done

  if [[ -z "${tpid}" ]]; then
    stop_spinner "error" "failed to spawn tor"
    trap - EXIT INT TERM
    return 1
  fi

  for ((i = 0; i < 150; i++)); do
    if ! kill -0 "${tpid}" 2> /dev/null; then
      stop_spinner "error" "tor exited during bootstrap"
      trap - EXIT INT TERM
      return 1
    fi
    if [[ -f "${opsec_dir}/tor.log" ]] && grep -q 'Bootstrapped 100%' "${opsec_dir}/tor.log" 2> /dev/null; then
      stop_spinner "success" "tor started (pid: ${tpid})"
      trap - EXIT INT TERM
      return 0
    fi
    sleep 0.2
  done

  stop_spinner "warn" "tor still bootstrapping"
  trap - EXIT INT TERM
  return 0
}

terminate_tor_process() {
  local tpid="${1:-}"

  if [[ -z "${tpid}" || ! "${tpid}" =~ ^[0-9]+$ ]]; then
    return 1
  fi

  local i=0

  if ! kill -0 "${tpid}" 2> /dev/null; then
    log_warn "tor ${tpid} not running"
    return 0
  fi

  trap 'cleanup_spinner' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  start_spinner "stopping tor (pid: ${tpid})"
  kill -INT "${tpid}" 2> /dev/null || true

  for ((i = 0; i < 30; i++)); do
    if ! kill -0 "${tpid}" 2> /dev/null; then
      break
    fi
    sleep 0.1
  done

  if kill -0 "${tpid}" 2> /dev/null; then
    kill -9 "${tpid}" 2> /dev/null || true
  fi

  stop_spinner "success" "tor terminated"
  trap - EXIT INT TERM
  return 0
}

shred_tor_state() {
  local opsec_dir="${1:-}"
  local torrc="${2:-}"
  local tor_data="${3:-}"
  local pid_file="${4:-}"

  trap 'cleanup_spinner' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  start_spinner "shredding tor state"

  [[ -f "${torrc}" ]] && shred_file "${torrc}" 1
  [[ -f "${pid_file}" ]] && shred_file "${pid_file}" 1
  [[ -f "${opsec_dir}/tor.log" ]] && shred_file "${opsec_dir}/tor.log" 1
  [[ -f "${opsec_dir}/proxychains.conf" ]] && shred_file "${opsec_dir}/proxychains.conf" 1

  if [[ -d "${tor_data}" ]]; then
    find "${tor_data}" -type f -exec shred -u {} \; 2> /dev/null || true
    rm -rf "${tor_data}"
  fi

  stop_spinner "success" "tor state shredded"
  trap - EXIT INT TERM
}

stop_tor() {
  local opsec_dir="${1:-}"
  local torrc="${2:-}"
  local tor_data="${3:-}"
  local pid_file="${4:-}"

  local tpid=""

  if [[ ! -f "${pid_file}" ]]; then
    log_warn "tor pid file not found"
    shred_tor_state "${opsec_dir}" "${torrc}" "${tor_data}" "${pid_file}"
    return 0
  fi

  tpid=$(tr -d ' \n' < "${pid_file}" 2> /dev/null || true)
  if [[ -n "${tpid}" && "${tpid}" =~ ^[0-9]+$ ]]; then
    terminate_tor_process "${tpid}" || true
  fi
  shred_tor_state "${opsec_dir}" "${torrc}" "${tor_data}" "${pid_file}"
}

run_tor_command() {
  local opsec_dir="${1:-}"
  local torrc="${2:-}"
  local tor_data="${3:-}"
  local pid_file="${4:-}"
  shift 4

  if [[ $# -eq 0 || "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    echo "usage: net tor run <command> [args...]"
    return 0
  fi

  require_cmd proxychains4 || return 1

  if ! get_tor_pid "${pid_file}" > /dev/null && ! is_tor_route_running "${opsec_dir}"; then
    start_tor "${opsec_dir}" "${torrc}" "${tor_data}" "${pid_file}" || return 1
  fi

  local run_pconf="${opsec_dir}/proxychains.conf"
  if [[ -f "${run_pconf}" ]]; then
    proxychains4 -f "${run_pconf}" -q "$@"
  else
    proxychains4 -q "$@"
  fi
}

check_tor_connection() {
  local opsec_dir="${1:-}"
  local pid_file="${2:-}"

  require_cmd curl jq || return 1

  if ! get_tor_pid "${pid_file}" > /dev/null && ! is_tor_route_running "${opsec_dir}"; then
    log_warn "tor not running"
    return 1
  fi

  local -a curl_args=(-s --max-time 15)
  if [[ ! -f "${opsec_dir}/route.state" ]]; then
    curl_args+=(--socks5-hostname "127.0.0.1:${TOR_SOCKS_PORT}")
  fi

  trap 'cleanup_spinner' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  start_spinner "checking tor routing"

  local response
  response=$(curl "${curl_args[@]}" https://check.torproject.org/api/ip 2> /dev/null || true)

  if [[ -z "${response}" ]]; then
    stop_spinner "error" "failed to reach tor check service"
    trap - EXIT INT TERM
    return 1
  fi

  local is_tor="" exit_ip=""
  if is_tor=$(printf '%s\n' "${response}" | jq -r 'if type == "object" and has("IsTor") then .IsTor else empty end' 2> /dev/null) \
    && exit_ip=$(printf '%s\n' "${response}" | jq -r '.IP // empty' 2> /dev/null) \
    && [[ -n "${is_tor}" ]]; then
    if [[ "${is_tor}" == "true" ]]; then
      stop_spinner "success" "tor verified (${exit_ip})"
    else
      stop_spinner "warn" "not routed through tor (${exit_ip})"
    fi
    trap - EXIT INT TERM
  else
    stop_spinner "error" "invalid tor check response"
    trap - EXIT INT TERM
    return 1
  fi
}

start_route_tor() {
  local opsec_dir="${1:-}"
  local torrc="${2:-}"
  local tor_data="${3:-}"
  local pid_file="${4:-}"
  local termux_uid="${5:-}"
  local termux_gid="${6:-}"

  require_cmd tor setpriv || return 1

  local tor_bin=""
  tor_bin=$(command -v tor)

  local managed_pid="" existing_pid="" managed_gid=""
  managed_pid=$(get_tor_pid "${pid_file}" || true)
  existing_pid=$(pgrep -x tor 2> /dev/null | head -n 1 || true)
  if [[ -n "${existing_pid}" ]]; then
    if [[ -n "${managed_pid}" && "${managed_pid}" == "${existing_pid}" ]]; then
      managed_gid=$(get_pid_gid "${managed_pid}" || true)
      if [[ "${managed_gid}" == "${TOR_ROUTE_GID}" ]] && grep -q '^TransPort ' "${torrc}" 2> /dev/null; then
        return 0
      fi
      terminate_tor_process "${managed_pid}" || true
    else
      log_error "external tor running"
      return 1
    fi
  fi

  mkdir -p "${opsec_dir}" "${tor_data}"
  chmod 700 "${tor_data}"
  rm -f "${pid_file}" "${opsec_dir}/tor.log"

  ensure_proxychains_config "${opsec_dir}"

  cat << EOF > "${torrc}"
SocksPort 127.0.0.1:${TOR_SOCKS_PORT} IsolateDestAddr IsolateDestPort
TransPort 127.0.0.1:${TOR_TRANS_PORT} IsolateClientAddr IsolateClientProtocol IsolateDestAddr IsolateDestPort
DNSPort 127.0.0.1:${TOR_DNS_PORT}
VirtualAddrNetworkIPv4 ${TOR_VIRT_NET}
AutomapHostsOnResolve 1
ClientOnly 1
PublishServerDescriptor 0
SafeLogging 1
TestSocks 1
Log notice file ${opsec_dir}/tor.log
DataDirectory ${tor_data}
PidFile ${pid_file}
EOF

  # Keep Termux UID ownership so non-root commands can read state later
  restore_home_owner "${opsec_dir}"
  restore_home_owner "${tor_data}"
  restore_home_owner "${torrc}"
  restore_home_owner "${opsec_dir}/proxychains.conf"

  # Termux UID lets Tor link libz; GID 9050 isolates Tor in iptables
  local -a tor_exec=(
    setpriv
    "--reuid=${termux_uid}"
    "--regid=${TOR_ROUTE_GID}"
    "--groups=3003,${termux_gid}"
    "${tor_bin}"
  )

  if ! "${tor_exec[@]}" --verify-config -f "${torrc}" > /dev/null 2>&1; then
    log_error "torrc syntax error"
    return 1
  fi

  touch "${opsec_dir}/tor.log"
  restore_home_owner "${opsec_dir}/tor.log"
  "${tor_exec[@]}" -f "${torrc}" >> "${opsec_dir}/tor.log" 2>&1 &
  local bg_pid=$!

  trap 'cleanup_spinner' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  start_spinner "waiting for tor"

  local tpid="" i=0
  for ((i = 0; i < 50; i++)); do
    tpid=$(get_tor_pid "${pid_file}" || true)
    if [[ -n "${tpid}" ]]; then
      break
    fi
    if ! kill -0 "${bg_pid}" 2> /dev/null; then
      break
    fi
    sleep 0.1
  done

  if [[ -z "${tpid}" ]]; then
    stop_spinner "error" "failed to spawn tor"
    trap - EXIT INT TERM
    return 1
  fi

  local bootstrapped=0
  for ((i = 0; i < 200; i++)); do
    if ! kill -0 "${tpid}" 2> /dev/null; then
      stop_spinner "error" "tor exited during bootstrap"
      trap - EXIT INT TERM
      return 1
    fi
    if [[ -f "${opsec_dir}/tor.log" ]] && grep -q 'Bootstrapped 100%' "${opsec_dir}/tor.log" 2> /dev/null; then
      bootstrapped=1
      break
    fi
    sleep 0.2
  done

  if ((bootstrapped == 0)); then
    cleanup_spinner
    trap - EXIT INT TERM
    terminate_tor_process "${tpid}" || true
    log_error "tor did not finish bootstrap"
    return 1
  fi

  restore_home_owner "${opsec_dir}/tor.log"
  restore_home_owner "${pid_file}"
  stop_spinner "success" "tor started (pid: ${tpid})"
  trap - EXIT INT TERM
  return 0
}

release_route_wakelock() {
  local opsec_dir="${1:-}"
  local termux_uid="${2:-}"
  local termux_gid="${3:-}"
  local wake_file="${opsec_dir}/route.wakelock"

  if [[ -f "${wake_file}" ]]; then
    if command -v termux-wake-unlock > /dev/null 2>&1 && command -v setpriv > /dev/null 2>&1 \
      && [[ -n "${termux_uid}" && -n "${termux_gid}" ]]; then
      local unlock_bin=""
      unlock_bin=$(command -v termux-wake-unlock)
      setpriv --reuid="${termux_uid}" --regid="${termux_gid}" --groups="3003,${termux_gid}" "${unlock_bin}" 2> /dev/null || true
    fi
    rm -f "${wake_file}" 2> /dev/null || true
  fi
}

enable_tor_route() {
  local opsec_dir="${1:-}"
  local torrc="${2:-}"
  local tor_data="${3:-}"
  local pid_file="${4:-}"

  local ipt="" ip6=""
  ipt=$(get_iptables_bin)
  ip6=$(get_ip6tables_bin)
  if [[ -z "${ipt}" ]]; then
    log_error "missing iptables"
    return 1
  fi
  if [[ -z "${ip6}" ]]; then
    log_warn "ip6tables missing; ipv6 open"
  fi

  local tpid="" tgid=""
  tpid=$(get_tor_pid "${pid_file}" || true)
  tgid=$(get_pid_gid "${tpid}" || true)
  if is_route_rules_active && [[ -n "${tpid}" && "${tgid}" == "${TOR_ROUTE_GID}" ]]; then
    log_warn "tor route already active"
    return 0
  fi

  local owner="" termux_uid="" termux_gid=""
  owner=$(get_termux_owner) || return 1
  termux_uid="${owner%%:*}"
  termux_gid="${owner##*:}"

  if has_active_vpn_iface; then
    log_warn "vpn active; may conflict"
  fi

  local acquired_wake=0
  mkdir -p "${opsec_dir}"
  restore_home_owner "${opsec_dir}"
  if command -v termux-wake-lock > /dev/null 2>&1 && command -v setpriv > /dev/null 2>&1; then
    local lock_bin=""
    lock_bin=$(command -v termux-wake-lock)
    setpriv --reuid="${termux_uid}" --regid="${termux_gid}" --groups="3003,${termux_gid}" "${lock_bin}" 2> /dev/null || true
    touch "${opsec_dir}/route.wakelock"
    restore_home_owner "${opsec_dir}/route.wakelock"
    acquired_wake=1
  fi

  if ! start_route_tor "${opsec_dir}" "${torrc}" "${tor_data}" "${pid_file}" "${termux_uid}" "${termux_gid}"; then
    if ((acquired_wake == 1)); then
      release_route_wakelock "${opsec_dir}" "${termux_uid}" "${termux_gid}"
    fi
    return 1
  fi

  if ! apply_route_rules; then
    teardown_route_rules
    stop_tor "${opsec_dir}" "${torrc}" "${tor_data}" "${pid_file}"
    if ((acquired_wake == 1)); then
      release_route_wakelock "${opsec_dir}" "${termux_uid}" "${termux_gid}"
    fi
    restore_home_owner "${opsec_dir}"
    log_error "failed to apply route rules"
    return 1
  fi

  cat << EOF > "${opsec_dir}/route.state"
gid=${TOR_ROUTE_GID}
trans_port=${TOR_TRANS_PORT}
dns_port=${TOR_DNS_PORT}
EOF
  restore_home_owner "${opsec_dir}/route.state"
  log_success "tor route enabled"
}

disable_tor_route() {
  local opsec_dir="${1:-}"
  local torrc="${2:-}"
  local tor_data="${3:-}"
  local pid_file="${4:-}"

  # Always clear firewall first so connectivity returns even if Tor died
  teardown_route_rules

  if [[ -f "${opsec_dir}/route.state" ]]; then
    shred_file "${opsec_dir}/route.state" 1 || rm -f "${opsec_dir}/route.state" 2> /dev/null || true
  fi

  stop_tor "${opsec_dir}" "${torrc}" "${tor_data}" "${pid_file}"

  local owner="" termux_uid="" termux_gid=""
  owner=$(get_termux_owner 2> /dev/null || true)
  if [[ -n "${owner}" ]]; then
    termux_uid="${owner%%:*}"
    termux_gid="${owner##*:}"
  fi
  release_route_wakelock "${opsec_dir}" "${termux_uid}" "${termux_gid}"
  restore_home_owner "${opsec_dir}"
  log_success "tor route disabled"
}

status_tor_route() {
  local pid_file="${1:-}"

  local tpid="" tgid=""
  tpid=$(get_tor_pid "${pid_file}" || true)
  tgid=$(get_pid_gid "${tpid}" || true)

  local nat_on=0 filter_on=0 ipv6_on=0
  is_nat_rule_active && nat_on=1
  is_filter_rule_active && filter_on=1
  is_ipv6_rule_active && ipv6_on=1

  local -a rules=()
  ((nat_on == 1)) && rules+=("nat")
  ((filter_on == 1)) && rules+=("filter")
  ((ipv6_on == 1)) && rules+=("ipv6")
  local rules_desc="none"
  if [[ ${#rules[@]} -gt 0 ]]; then
    local IFS=','
    rules_desc="${rules[*]}"
  fi

  if ((nat_on == 1 && filter_on == 1)) && [[ -n "${tpid}" && "${tgid}" == "${TOR_ROUTE_GID}" ]]; then
    log_success "tor route: active"
    log_info "daemon: pid ${tpid} (gid ${tgid})"
    log_info "rules: ${rules_desc}"
  elif ((nat_on == 1 || filter_on == 1 || ipv6_on == 1)); then
    log_warn "tor route: degraded"
    log_info "rules: ${rules_desc}"
    log_info "run: net tor route off"
  else
    log_warn "tor route: inactive"
  fi

  if command -v settings > /dev/null 2>&1; then
    local dns_mode="" dns_spec=""
    dns_mode=$(settings get global private_dns_mode 2> /dev/null || true)
    dns_spec=$(settings get global private_dns_specifier 2> /dev/null || true)
    if [[ "${dns_mode}" == "hostname" && -n "${dns_spec}" && "${dns_spec}" != "null" ]]; then
      if ((${#dns_spec} <= 23)); then
        log_info "private dns: ${dns_spec}"
      else
        log_info "private dns: active"
        printf '  %s\n' "${dns_spec}" >&2
      fi
    fi
  fi
}

route_usage() {
  echo "usage: net tor route <on|off|status>"
  echo ""
  echo "route device traffic via tor (root)."
  echo ""
  echo "actions:"
  echo "  on                 enable global routing"
  echo "  off                disable & clear rules"
  echo "  status             show route state"
}

usage() {
  echo "usage: net tor <action> [args]"
  echo ""
  echo "actions:"
  echo "  start              spawn isolated tor daemon"
  echo "  stop               terminate tor & shred state"
  echo "  run <cmd> [args]   run command via proxychains"
  echo "  check              verify routing & exit ip"
  echo "  route <on|off|st>  global tor routing (root)"
}

main() {
  local action="${1:-start}"
  if [[ "${action}" == "-h" || "${action}" == "--help" ]]; then
    usage
    exit 0
  fi

  local cache_dir="${XDG_CACHE_HOME:-${HOME}/.cache}/muxrc"
  local opsec_dir="${cache_dir}/run"
  local torrc="${opsec_dir}/torrc"
  local tor_data="${opsec_dir}/tor_data"
  local pid_file="${opsec_dir}/tor.pid"

  if [[ "${action}" == "route" ]]; then
    local subaction="${2:-status}"
    if [[ "${subaction}" == "-h" || "${subaction}" == "--help" ]]; then
      route_usage
      exit 0
    fi

    require_root || exit 1
    case "${subaction}" in
      on)
        enable_tor_route "${opsec_dir}" "${torrc}" "${tor_data}" "${pid_file}" || exit 1
        ;;
      off)
        disable_tor_route "${opsec_dir}" "${torrc}" "${tor_data}" "${pid_file}"
        ;;
      status)
        status_tor_route "${pid_file}"
        ;;
      *)
        log_error "unknown route action (see -h)"
        route_usage
        exit 1
        ;;
    esac
    exit 0
  fi

  check_dependencies || exit 1
  require_non_root || exit 1

  if [[ "${action}" == "start" || "${action}" == "stop" ]] && [[ -f "${opsec_dir}/route.state" ]]; then
    log_error "tor route active"
    exit 1
  fi

  case "${action}" in
    start)
      start_tor "${opsec_dir}" "${torrc}" "${tor_data}" "${pid_file}" || exit 1
      ;;
    stop)
      stop_tor "${opsec_dir}" "${torrc}" "${tor_data}" "${pid_file}"
      ;;
    run)
      shift
      run_tor_command "${opsec_dir}" "${torrc}" "${tor_data}" "${pid_file}" "$@"
      ;;
    check)
      check_tor_connection "${opsec_dir}" "${pid_file}"
      ;;
    *)
      log_error "unknown action: ${action} (see -h)"
      usage
      exit 1
      ;;
  esac
}

main "$@"
