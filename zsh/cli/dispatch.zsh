#####################
# Custom tools router
#####################

typeset -g MUXRC_DIR="${MUXRC_DIR:-${ZSH_CONFIG_DIR:+${ZSH_CONFIG_DIR:h}}}"
typeset -g MUXRC_DIR="${MUXRC_DIR:-$HOME/muxrc}"
source "${MUXRC_DIR}/sh/init.sh"

###############
# Network Tools
###############
_net_help() {
  cat << 'EOF'
net: network & tor tools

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
      bash "${MUXRC_DIR}/bash/net/tor.sh" "$@"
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
media: media & file processing tools

usage: media <command> [args]

commands:
  dupes <dir>          find duplicate files
  spoof [pre] <target> inject decoy metadata (file/dir)
  sync <target>        sync dates to exif (file/dir)
  dirdate <dir>        set image dates from folder name
  compress [opt] <tgt> compress video to hevc (file/dir)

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

