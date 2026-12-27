########################
# Muxrc command & helper
########################

typeset -g MUXRC_DIR="${MUXRC_DIR:-${ZSH_CONFIG_DIR:+${ZSH_CONFIG_DIR:h}}}"
typeset -g MUXRC_DIR="${MUXRC_DIR:-$HOME/muxrc}"
source "${MUXRC_DIR}/sh/init.sh"

############
# Muxrc Sync
############
_muxrc_sync() {
  if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    echo "usage: muxrc sync"
    echo "pull repository updates and sync plugins."
    return 0
  fi

  if [[ "$EUID" -eq 0 ]]; then
    log_error "do not run as root"
    return 1
  fi

  local muxrc_dir="${MUXRC_DIR}"
  local install_script="${muxrc_dir}/install.sh"
  local plugins_dir="${XDG_DATA_HOME:-$HOME/.local/share}/zsh/plugins"

  if [[ ! -d "$muxrc_dir" ]]; then
    log_error "muxrc dir not found"
    return 1
  fi

  local old_head=""
  local new_head=""
  old_head=$(git -C "$muxrc_dir" rev-parse HEAD 2> /dev/null)

  local upstream_branch
  upstream_branch=$(git -C "$muxrc_dir" rev-parse --abbrev-ref '@{u}' 2> /dev/null || echo "origin/main")

  local sync_err=""
  local sync_out=""
  local sync_ok=0
  local interrupted=0
  local plugins_changed=0
  sync_err=$(make_temp_file "sync.err")

  setopt localoptions localtraps
  {
    trap 'interrupted=130' INT
    trap 'interrupted=143' TERM

    start_spinner "syncing repository"
    if git -C "$muxrc_dir" fetch -q 2> "$sync_err" && (( ! interrupted )) && \
       git -C "$muxrc_dir" reset --hard -q "${upstream_branch}" 2> "$sync_err" && (( ! interrupted )); then
      new_head=$(git -C "$muxrc_dir" rev-parse HEAD 2> /dev/null)
      if [[ "$old_head" == "$new_head" ]]; then
        stop_spinner "success" "repository up to date"
      else
        stop_spinner "success" "repository updated"
      fi
      sync_ok=1
    elif (( ! interrupted )); then
      stop_spinner "error" "failed to sync repository"
      if [[ -s "$sync_err" ]]; then
        local err_line
        while IFS= read -r err_line; do
          [[ -n "$err_line" ]] && print -u2 "$err_line"
        done < "$sync_err"
      fi
    fi

    if (( ! interrupted && sync_ok )) && [[ -f "$muxrc_dir/bash/common/sync.sh" ]]; then
      sync_out=$(make_temp_file "sync.out")
      bash "$muxrc_dir/bash/common/sync.sh" "$plugins_dir" 2>&1 | tee "$sync_out"
      if (( ! interrupted )) && { grep -q "updated " "$sync_out" 2> /dev/null || grep -q "cloned " "$sync_out" 2> /dev/null; }; then
        plugins_changed=1
        local -a _dumps=("${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump"*(N))
        (( ${#_dumps[@]} > 0 )) && rm -f -- "${_dumps[@]}" 2> /dev/null || true
      fi
    fi
  } always {
    trap - INT TERM
    cleanup_spinner
    [[ -n "$sync_err" ]] && rm -f -- "$sync_err" 2> /dev/null
    [[ -n "$sync_out" ]] && rm -f -- "$sync_out" 2> /dev/null
  }

  if (( interrupted )); then
    return "$interrupted"
  fi

  if (( ! sync_ok )); then
    return 1
  fi

  if [[ "$old_head" == "$new_head" && $plugins_changed -eq 0 ]]; then
    return 0
  fi

  if [[ "$old_head" != "$new_head" ]]; then
    if [[ -f "$install_script" ]]; then
      local old_inst=""
      local new_inst=""
      old_inst=$(git -C "$muxrc_dir" rev-parse "${old_head}:install.sh" 2> /dev/null || true)
      new_inst=$(git -C "$muxrc_dir" rev-parse "${new_head}:install.sh" 2> /dev/null || true)
      if [[ -n "$old_inst" && "$old_inst" != "$new_inst" ]]; then
        MUXRC_SKIP_PLUGIN_SYNC=1 bash "$install_script"
      fi
    fi
  fi

  local zshrc_file="${ZSH_CONFIG_DIR:-${muxrc_dir}/zsh}/.zshrc"
  if [[ -f "$zshrc_file" ]] && ! zsh -n "$zshrc_file" 2> /dev/null; then
    log_error "syntax check failed on .zshrc"
    log_warn "reload aborted"
    return 1
  fi

  log_success "sync complete"
  exec zsh
}

#############
# Muxrc Panic
#############
_muxrc_panic() {
  bash "${MUXRC_DIR}/bash/common/panic.sh" "$@"
  local exit_code=$?
  if [[ $exit_code -eq 0 ]]; then
    local arg
    local is_dry=0
    for arg in "$@"; do
      if [[ "$arg" == "-n" || "$arg" == "--dry-run" || "$arg" == "-h" || "$arg" == "--help" ]]; then
        is_dry=1
        break
      fi
    done
    if [[ $is_dry -eq 0 ]]; then
      HISTSIZE=0
      SAVEHIST=0
      if whence fc > /dev/null 2>&1; then
        fc -p
      fi
    fi
  fi
  return $exit_code
}

############
# Muxrc Help
############
_muxrc_help() {
  cat << 'EOF'
usage: muxrc <command> [args]

commands:
  sync                    update
  panic [flags]           emergency

tools:
  net <command>           network tools    (-h)
  media <command>         media processing (-h)

run 'muxrc <cmd> -h' or '<prefix> -h' for details
EOF
}

###############
# Muxrc Command
###############
muxrc() {
  local subcmd="${1:-}"

  case "$subcmd" in
    sync | update)
      shift
      _muxrc_sync "$@"
      ;;
    panic)
      shift
      _muxrc_panic "$@"
      ;;
    -h | --help)
      _muxrc_help
      ;;
    "")
      _muxrc_help
      ;;
    *)
      log_error "unknown command: $subcmd"
      return 1
      ;;
  esac
}
