#!/data/data/com.termux/files/usr/bin/bash

######################
# Target Network Recon
######################
set -euo pipefail

source "$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")/init.sh"

check_dependencies() {
  local tor_mode="${1:-0}"
  local do_dns="${2:-1}"
  local do_http="${3:-1}"

  require_cmd awk || return 1
  if ((do_dns == 1)); then
    require_cmd dig whois || return 1
  fi
  if ((do_http == 1)); then
    require_cmd curl openssl || return 1
  fi
  if ((tor_mode == 1)); then
    require_cmd proxychains4 || return 1
  fi
  return 0
}

usage() {
  echo "usage: net recon [options] <target>"
  echo ""
  echo "inspect dns, whois, http, and tls cert."
  echo ""
  echo "options:"
  echo "  --dns              dns and whois checks only"
  echo "  --http             http and tls checks only"
  echo "  -p, --port <p>     http/tls port (default: 443)"
  echo "  --tor              route via tor/proxychains"
}

validate_port() {
  local port="${1:-}"
  if [[ ! "${port}" =~ ^[0-9]+$ ]] || ((10#${port} < 1 || 10#${port} > 65535)); then
    log_error "invalid port (1-65535)"
    return 1
  fi
  return 0
}

run_net_tool() {
  local secs="${1}"
  local tor_mode="${2}"
  shift 2

  local -a cmd=("$@")
  if ((tor_mode == 1)); then
    require_cmd proxychains4 || return 1
    ensure_tor_ready || return 1
    local run_pconf=""
    run_pconf=$(get_tor_proxychains_conf)
    if [[ -f "${run_pconf}" ]]; then
      cmd=("proxychains4" "-f" "${run_pconf}" "-q" "${cmd[@]}")
    else
      cmd=("proxychains4" "-q" "${cmd[@]}")
    fi
  fi

  if command -v timeout > /dev/null 2>&1; then
    timeout "${secs}" "${cmd[@]}"
  else
    "${cmd[@]}"
  fi
}

run_dig_query() {
  local tor_mode="${1}"
  shift
  if ((tor_mode == 1)); then
    run_net_tool 10 1 dig +short +tcp +time=8 +tries=1 "$@"
  else
    run_net_tool 8 0 dig +short +time=5 +tries=1 "$@"
  fi
}

section_dns() {
  local host="${1}"
  local is_ip="${2}"
  local tor_mode="${3}"

  printf "\n[dns]\n"
  if ((is_ip == 1)); then
    local ptr=""
    ptr=$(run_dig_query "${tor_mode}" -x "${host}" 2> /dev/null | awk '!/^;;/' || true)
    printf "  %-5s: %s\n" "PTR" "${ptr:-(none)}"
    return 0
  fi

  local rtype="" res="" joined=""
  for rtype in A AAAA MX NS TXT; do
    res=$(run_dig_query "${tor_mode}" "${host}" "${rtype}" 2> /dev/null | awk '!/^;;/ && NF' || true)
    if [[ -n "${res}" ]]; then
      joined=$(printf '%s\n' "${res}" | awk 'NR==1 {out=$0; next} NR<=4 {out=out ", " $0} END {if (NR>4) out=out " (+)"; print out}')
      printf "  %-5s: %s\n" "${rtype}" "${joined}"
    fi
  done
}

section_whois() {
  local host="${1}"
  local tor_mode="${2}"

  printf "\n[whois]\n"
  local raw=""
  raw=$(run_net_tool 12 "${tor_mode}" whois "${host}" 2> /dev/null || true)

  if [[ -z "${raw}" ]]; then
    log_warn "whois lookup unavailable"
    return 0
  fi

  local summary=""
  summary=$(printf '%s\n' "${raw}" | awk '
    BEGIN { IGNORECASE = 1; n = 0 }
    /^[[:space:]]*(Registrar:|Creation Date:|Registry Expiry Date:|Updated Date:|Name Server:|OrgName:|Organization:|NetName:|CIDR:|Country:|inetnum:)/ {
      gsub(/^[[:space:]]+|[[:space:]]+$/, "")
      if (!seen[$0]++ && n < 20) {
        print "  " $0
        n++
      }
    }
  ')
  if [[ -n "${summary}" ]]; then
    printf '%s\n' "${summary}"
  else
    printf "  (no summary fields matched)\n"
  fi
}

section_http() {
  local target_url="${1}"
  local tor_mode="${2}"

  printf "\n[http]\n"
  local raw=""
  if ((tor_mode == 1)); then
    raw=$(curl -sSIL --max-time 10 --proto '=http,https' --socks5-hostname 127.0.0.1:9050 "${target_url}" 2> /dev/null || true)
  else
    raw=$(curl -sSIL --max-time 10 --proto '=http,https' "${target_url}" 2> /dev/null || true)
  fi

  if [[ -z "${raw}" ]]; then
    log_warn "http request failed"
    return 0
  fi

  printf '%s\n' "${raw}" | awk '
    BEGIN { IGNORECASE = 1 }
    { gsub(/\r/, "") }
    /^HTTP\// { print "  " $0; next }
    /^(server|location|content-type|strict-transport-security|content-security-policy|x-frame-options|x-content-type-options):/ {
      print "  " $0
    }
  '
}

section_tls() {
  local host="${1}"
  local port="${2}"
  local tor_mode="${3}"

  printf "\n[tls]\n"
  local connect_host="${host}"
  if [[ "${host}" == *:* ]]; then
    connect_host="[${host}]"
  fi

  local cert_info=""
  cert_info=$(run_net_tool 10 "${tor_mode}" openssl s_client -servername "${host}" -connect "${connect_host}:${port}" < /dev/null 2> /dev/null | openssl x509 -noout -subject -issuer -dates -ext subjectAltName 2> /dev/null || true)

  if [[ -z "${cert_info}" ]]; then
    log_warn "tls handshake unavailable"
    return 0
  fi

  printf '%s\n' "${cert_info}" | awk '
    /^[[:space:]]*$/ { next }
    { gsub(/^[[:space:]]+/, ""); print "  " $0 }
  '
}

main() {
  local tor_mode=0
  local do_dns=0
  local do_http=0
  local custom_port=""
  local target=""
  local stop_opts=0

  while [[ $# -gt 0 ]]; do
    if ((stop_opts == 0)); then
      case "$1" in
        -h | --help)
          usage
          exit 0
          ;;
        --tor)
          tor_mode=1
          ;;
        --dns)
          do_dns=1
          ;;
        --http)
          do_http=1
          ;;
        -p | --port)
          shift
          if [[ $# -eq 0 ]]; then
            log_error "missing port value"
            exit 1
          fi
          custom_port="$1"
          ;;
        --port=*)
          custom_port="${1#*=}"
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
    log_error "usage: net recon [opts] <target>"
    exit 1
  fi

  if [[ -n "${custom_port}" ]]; then
    validate_port "${custom_port}" || exit 1
  fi

  if ((do_dns == 0 && do_http == 0)); then
    do_dns=1
    do_http=1
  fi

  local scheme="https"
  local default_port="443"
  local rest="${target}"
  local explicit_http=0

  if [[ "${target}" == https://* ]]; then
    scheme="https"
    default_port="443"
    rest="${target#https://}"
  elif [[ "${target}" == http://* ]]; then
    scheme="http"
    default_port="80"
    rest="${target#http://}"
    explicit_http=1
  fi

  local hostport="${rest}"
  local url_path=""
  if [[ "${rest}" == */* ]]; then
    hostport="${rest%%/*}"
    url_path="/${rest#*/}"
  fi

  local host="" url_port=""
  if [[ "${hostport}" == \[* ]]; then
    host="${hostport#[}"
    host="${host%%]*}"
    if [[ "${hostport}" == *]:* ]]; then
      url_port="${hostport##*]:}"
    fi
  elif [[ "${hostport}" == *:* && "${hostport}" != *:*:* ]]; then
    host="${hostport%%:*}"
    url_port="${hostport##*:}"
  else
    host="${hostport}"
  fi

  if [[ -z "${host}" || "${host}" == -* || ! "${host}" =~ ^[A-Za-z0-9.:-]+$ ]]; then
    log_error "invalid target host"
    exit 1
  fi

  if [[ -n "${url_port}" ]]; then
    validate_port "${url_port}" || exit 1
  fi

  local port="${custom_port:-${url_port:-${default_port}}}"
  if [[ -n "${custom_port}" && "${custom_port}" == "80" && "${target}" != https://* ]]; then
    scheme="http"
  fi

  local is_ip=0
  if [[ "${host}" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ || "${host}" == *:* ]]; then
    is_ip=1
  fi

  check_dependencies "${tor_mode}" "${do_dns}" "${do_http}" || exit 1
  require_non_root || exit 1

  if ((tor_mode == 1)); then
    ensure_tor_ready || exit 1
  fi

  if ((do_dns == 1)); then
    section_dns "${host}" "${is_ip}" "${tor_mode}"
    section_whois "${host}" "${tor_mode}"
  fi

  if ((do_http == 1)); then
    local url_host="${host}"
    if [[ "${host}" == *:* ]]; then
      url_host="[${host}]"
    fi
    local target_url="${scheme}://${url_host}:${port}${url_path}"
    if [[ ("${scheme}" == "https" && "${port}" == "443") || ("${scheme}" == "http" && "${port}" == "80") ]]; then
      target_url="${scheme}://${url_host}${url_path}"
    fi

    section_http "${target_url}" "${tor_mode}"
    if ((explicit_http == 0)) || [[ -n "${custom_port}" && "${port}" != "80" ]]; then
      section_tls "${host}" "${port}" "${tor_mode}"
    fi
  fi
}

main "$@"
