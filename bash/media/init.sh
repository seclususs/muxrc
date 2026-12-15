#!/data/data/com.termux/files/usr/bin/bash

####################
# Media Domain Setup
####################

_media_init_dir="$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")"
_repo_dir="$(dirname "$(dirname "${_media_init_dir}")")"
export MUXRC_DIR="${MUXRC_DIR:-${_repo_dir}}"

# shellcheck source=../../sh/init.sh
source "${MUXRC_DIR}/sh/init.sh"

setup_timezone() {
  # Android does not export TZ by default; fetch from system property for Perl/exiftool
  if [[ -z "${TZ:-}" ]] && command -v getprop > /dev/null 2>&1; then
    local sys_tz
    sys_tz=$(getprop persist.sys.timezone 2> /dev/null || true)
    if [[ -n "${sys_tz}" ]]; then
      export TZ="${sys_tz}"
    fi
  fi
}

unset _media_init_dir _repo_dir
