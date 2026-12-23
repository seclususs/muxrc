#####################
# Custom tools router
#####################

typeset -g MUXRC_DIR="${MUXRC_DIR:-${ZSH_CONFIG_DIR:+${ZSH_CONFIG_DIR:h}}}"
typeset -g MUXRC_DIR="${MUXRC_DIR:-$HOME/muxrc}"
source "${MUXRC_DIR}/sh/init.sh"

_run_as_root() {
  if [[ "$EUID" -eq 0 ]]; then
    bash "$@"
  elif (( $+functions[sudo] )) || whence sudo > /dev/null 2>&1; then
    sudo bash "$@"
  else
    log_error "root required"
    return 1
  fi
}

_has_help_flag() {
  (( $@[(Ie)-h] || $@[(Ie)--help] ))
}

###############
# Network Tools
###############
_net_help() {
  cat << 'EOF'
usage: net <command> [args]

commands:
  scan [opts] <tgt>    scan ports & services
  recon [opts] <tgt>   dns, whois, http & tls
  tor [action]         tor opsec service
  remote [action]      ssh remote manager

run 'net <command> -h' for subcommand details
EOF
}

net() {
  local subcmd="${1:-}"

  case "$subcmd" in
    -h | --help)
      _net_help
      return 0
      ;;
    scan)
      shift
      bash "${MUXRC_DIR}/bash/net/scan.sh" "$@"
      ;;
    recon)
      shift
      bash "${MUXRC_DIR}/bash/net/recon.sh" "$@"
      ;;
    tor)
      shift
      if [[ "${1:-}" == "route" ]] && ! _has_help_flag "$@"; then
        _run_as_root "${MUXRC_DIR}/bash/net/tor.sh" "$@"
      else
        bash "${MUXRC_DIR}/bash/net/tor.sh" "$@"
      fi
      ;;
    remote)
      shift
      bash "${MUXRC_DIR}/bash/net/remote.sh" "$@"
      ;;
    "")
      _net_help
      return 1
      ;;
    *)
      log_error "unknown command: $subcmd"
      return 1
      ;;
  esac
}

#############
# Media Tools
#############
_media_help() {
  cat << 'EOF'
usage: media <command> [args]

commands:
  dupes <dir>          find duplicate files
  spoof [pre] <tgt>    inject decoy metadata
  sync <tgt>           sync file & exif dates
  dirdate <dir>        set exif from folder
  compress [opt] <tgt> compress video to hevc
  frame [opts] <tgt>   extract best video frame

run 'media <command> -h' for subcommand details
EOF
}

media() {
  local subcmd="${1:-}"

  case "$subcmd" in
    -h | --help)
      _media_help
      return 0
      ;;
    dupes)
      shift
      bash "${MUXRC_DIR}/bash/media/dupes.sh" "$@"
      ;;
    spoof)
      shift
      bash "${MUXRC_DIR}/bash/media/spoof.sh" "$@"
      ;;
    sync)
      shift
      bash "${MUXRC_DIR}/bash/media/date-sync.sh" "$@"
      ;;
    dirdate)
      shift
      bash "${MUXRC_DIR}/bash/media/dir-date.sh" "$@"
      ;;
    compress)
      shift
      bash "${MUXRC_DIR}/bash/media/compress.sh" "$@"
      ;;
    frame)
      shift
      bash "${MUXRC_DIR}/bash/media/frame.sh" "$@"
      ;;
    dispatch | volume | play | monitor)
      if [[ -x /system/bin/media ]]; then
        /system/bin/media "$@"
      else
        log_error "system media binary not found"
        return 1
      fi
      ;;
    "")
      _media_help
      return 1
      ;;
    *)
      if [[ -x /system/bin/media ]] && /system/bin/media "$@" 2> /dev/null; then
        return $?
      fi
      log_error "unknown command: $subcmd"
      return 1
      ;;
  esac
}

