#!/data/data/com.termux/files/usr/bin/sh

###################
# Network utilities
###################

_interface_exists() {
  local target="${1}"
  [ -d "/sys/class/net/${target}" ] && return 0
  ip link show "${target}" > /dev/null 2>&1 && return 0
  ifconfig 2> /dev/null | grep -E "^${target}[: ]" > /dev/null 2>&1 && return 0
  return 1
}

##################################
# Detect active wireless interface
##################################
detect_interface() {
  local iface="${1:-}"

  if [ -n "${iface}" ]; then
    if ! _interface_exists "${iface}"; then
      log_error "interface '${iface}' not found"
      return 1
    fi
    printf "%s\n" "${iface}"
    return 0
  fi

  local detected=""
  local dev_path
  for dev_path in /sys/class/net/wlan*; do
    if [ -d "${dev_path}" ]; then
      detected="${dev_path##*/}"
      break
    fi
  done

  if [ -z "${detected}" ]; then
    detected=$(ip -o link show 2> /dev/null | awk -F': ' '{print $2}' | grep -E '^wlan' | head -n 1 || true)
  fi

  if [ -z "${detected}" ]; then
    detected=$(ifconfig 2> /dev/null | awk -F'[: ]' '/^[a-zA-Z0-9]/ {print $1}' | grep -E '^wlan' | head -n 1 || true)
  fi

  if [ -z "${detected}" ]; then
    detected="wlan0"
  fi

  if ! _interface_exists "${detected}"; then
    log_error "no wireless interface detected"
    return 1
  fi

  printf "%s\n" "${detected}"
  return 0
}
