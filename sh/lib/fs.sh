#!/data/data/com.termux/files/usr/bin/sh

###############
# Temp File API
###############

########################################
# Creates a temporary file in target/tmp
########################################
make_temp_file() {
  local prefix="${1:-muxrc}"
  local target_dir="${2:-${TMPDIR:-${PREFIX:-/data/data/com.termux/files/usr}/tmp}}"

  mktemp "${target_dir}/${prefix}.XXXXXX" 2> /dev/null || mktemp
}

#############################################
# Creates a temporary directory in target/tmp
#############################################
make_temp_dir() {
  local prefix="${1:-muxrc}"
  local target_dir="${2:-${TMPDIR:-${PREFIX:-/data/data/com.termux/files/usr}/tmp}}"

  mktemp -d "${target_dir}/${prefix}.XXXXXX" 2> /dev/null || mktemp -d
}
