#!/data/data/com.termux/files/usr/bin/bash

##########################
# HEVC Video Re-compressor
##########################
set -euo pipefail

source "$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")/init.sh"

CURRENT_TEMP=""

cleanup() {
  if [[ -n "${CURRENT_TEMP:-}" && -f "${CURRENT_TEMP}" ]]; then
    rm -f "${CURRENT_TEMP}" 2> /dev/null || true
  fi
}

trap cleanup EXIT
trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM

check_dependencies() {
  require_cmd ffmpeg touch mv stat find
}

usage() {
  echo "usage: media compress [--1080p] <file_or_directory>"
  echo "re-compress video file or directory using ffmpeg libx265"
  echo "hevc crf 18 with original audio/metadata copy."
  echo "options:"
  echo "  --1080p   downscale resolutions above 1080p keeping aspect ratio"
}

compress_video() {
  local target_file="${1:-}"
  local max_1080p="${2:-0}"

  if [[ -z "${target_file}" ]]; then
    log_error "usage: media compress <file>"
    return 1
  fi

  if [[ ! -f "${target_file}" ]]; then
    log_error "file '${target_file}' not found"
    return 1
  fi

  if [[ ! -r "${target_file}" ]]; then
    log_error "file '${target_file}' not readable"
    return 1
  fi

  if [[ ! -w "${target_file}" ]]; then
    log_error "file '${target_file}' not writable"
    return 1
  fi

  if [[ ! -s "${target_file}" ]]; then
    log_error "file is empty: ${target_file}"
    return 1
  fi

  local dir_name
  dir_name="$(dirname "${target_file}")"
  local file_name
  file_name="$(basename "${target_file}")"

  local ext="${file_name##*.}"
  if [[ "${ext}" == "${file_name}" ]]; then
    log_error "no file extension: ${target_file}"
    return 1
  fi

  local base="${file_name%.*}"
  local temp_file="${dir_name}/.${base}.muxrc-temp.${ext}"

  CURRENT_TEMP="${temp_file}"
  rm -f "${temp_file}" 2> /dev/null || true

  local orig_size
  orig_size=$(stat -c '%s' "${target_file}" 2> /dev/null || wc -c < "${target_file}")

  log_info "compressing ${file_name} to hevc"

  local -a mov_opts=()
  local ext_lower="${ext,,}"
  if [[ "${ext_lower}" == "webm" ]]; then
    log_error "webm does not support hevc"
    return 1
  fi
  if [[ "${ext_lower}" =~ ^(mp4|mov|m4v)$ ]]; then
    mov_opts=(-movflags use_metadata_tags)
  fi

  local -a vf_opts=()
  if [[ "${max_1080p}" -eq 1 ]]; then
    vf_opts=(-vf "scale='if(gte(iw,ih),if(gt(ih,1080),-2,trunc(iw/2)*2),if(gt(iw,1080),1080,trunc(iw/2)*2))':'if(gte(iw,ih),if(gt(ih,1080),1080,trunc(ih/2)*2),if(gt(iw,1080),-2,trunc(ih/2)*2))'")
  fi

  if ! ffmpeg -hide_banner -loglevel error -stats -y -i "${target_file}" \
    -map 0 -c copy -c:v libx265 -preset slow -crf 18 \
    ${vf_opts[@]+"${vf_opts[@]}"} \
    -map_metadata 0 ${mov_opts[@]+"${mov_opts[@]}"} \
    "${temp_file}"; then
    log_error "ffmpeg encoding failed"
    return 1
  fi

  if [[ ! -s "${temp_file}" ]]; then
    log_error "output file missing or empty"
    return 1
  fi

  touch -r "${target_file}" "${temp_file}" 2> /dev/null || true

  local new_size
  new_size=$(stat -c '%s' "${temp_file}" 2> /dev/null || wc -c < "${temp_file}")

  local orig_fmt
  orig_fmt=$(format_bytes "${orig_size}")
  local new_fmt
  new_fmt=$(format_bytes "${new_size}")

  if ((orig_size > 0 && new_size >= orig_size)); then
    rm -f "${temp_file}" 2> /dev/null || true
    CURRENT_TEMP=""
    log_warn "size increased: kept original"
  else
    mv -f "${temp_file}" "${target_file}"
    CURRENT_TEMP=""

    if ((orig_size > 0 && new_size < orig_size)); then
      local saved_pct
      saved_pct=$(awk -v o="${orig_size}" -v n="${new_size}" 'BEGIN { printf "%.1f", ((o - n) / o) * 100 }')
      log_success "${new_fmt} (-${saved_pct}%)"
    else
      log_success "${new_fmt}"
    fi
  fi
}

compress_batch() {
  local target_dir="${1}"
  local max_1080p="${2:-0}"
  local -a video_files=()
  local f

  while IFS= read -r -d '' f; do
    video_files+=("${f}")
  done < <(find "${target_dir}" -maxdepth 1 -type f \( -iname "*.mp4" -o -iname "*.mkv" -o -iname "*.mov" -o -iname "*.m4v" -o -iname "*.avi" \) -print0 2> /dev/null | sort -z)

  local total=${#video_files[@]}
  if [[ "${total}" -eq 0 ]]; then
    log_info "no supported videos in ${target_dir}"
    return 0
  fi

  local total_bytes=0
  local f_size
  for f in "${video_files[@]}"; do
    f_size=$(stat -c '%s' "${f}" 2> /dev/null || wc -c < "${f}")
    total_bytes=$((total_bytes + f_size))
  done
  local total_fmt
  total_fmt=$(format_bytes "${total_bytes}")

  log_info "found ${total} videos (${total_fmt})"
  local confirm=""
  log_prompt "start batch compression? [y/N]: "
  read -r confirm
  if [[ ! "${confirm}" =~ ^[Yy]$ ]]; then
    log_warn "aborted"
    return 1
  fi

  local idx=0
  local failed=0
  for f in "${video_files[@]}"; do
    idx=$((idx + 1))
    log_info "[${idx}/${total}] $(basename "${f}")"
    if ! compress_video "${f}" "${max_1080p}"; then
      failed=$((failed + 1))
    fi
  done

  if [[ "${failed}" -eq 0 ]]; then
    log_success "batch complete: ${total} files"
  else
    log_warn "batch failed: ${failed} file(s)"
  fi
}

main() {
  local target=""
  local max_1080p=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -h | --help)
        usage
        exit 0
        ;;
      --1080p)
        max_1080p=1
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
    shift
  done

  if [[ -z "${target}" ]]; then
    log_error "usage: media compress <path>"
    exit 1
  fi

  if [[ ! -e "${target}" ]]; then
    log_error "target '${target}' not found"
    exit 1
  fi

  check_dependencies || exit 1
  require_non_root || exit 1

  if [[ -d "${target}" ]]; then
    compress_batch "${target}" "${max_1080p}"
  elif [[ -f "${target}" ]]; then
    compress_video "${target}" "${max_1080p}"
  else
    log_error "unsupported target type: ${target}"
    exit 1
  fi
}

main "$@"
