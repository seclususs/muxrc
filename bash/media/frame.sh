#!/data/data/com.termux/files/usr/bin/bash

######################
# Best Frame Extractor
######################
set -euo pipefail

source "$(dirname "$(realpath "${BASH_SOURCE[0]:-$0}")")/init.sh"

CURRENT_TEMP=""
_HAS_BLURDETECT=-1

cleanup() {
  cleanup_spinner
  if [[ -n "${CURRENT_TEMP:-}" && -f "${CURRENT_TEMP}" ]]; then
    rm -f -- "${CURRENT_TEMP}" 2> /dev/null || true
  fi
}

trap cleanup EXIT
trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM

check_dependencies() {
  require_cmd ffmpeg ffprobe awk stat mv touch find
}

usage() {
  echo "usage: media frame [options] <target>"
  echo ""
  echo "extract best quality jpg frame from video."
  echo ""
  echo "options:"
  echo "  -o, --output <f>   output jpg path (single file)"
  echo "  -t, --time <ts>    extract at timestamp (s/hms)"
  echo "  -f, --force        overwrite existing jpg file"
}

validate_timestamp() {
  local ts="${1:-}"
  if [[ ! "${ts}" =~ ^([0-9]+(\.[0-9]+)?|[0-9]{1,2}:[0-5][0-9](\.[0-9]+)?|[0-9]+:[0-5][0-9]:[0-5][0-9](\.[0-9]+)?)$ ]]; then
    log_error "invalid timestamp format"
    return 1
  fi
  return 0
}

validate_video_file() {
  local target_file="${1:-}"
  validate_file_readable "${target_file}" || return 1

  if [[ ! -s "${target_file}" ]]; then
    log_error "file is empty"
    return 1
  fi

  local stream_type=""
  stream_type=$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_type \
    -of default=noprint_wrappers=1:nokey=1 -- "${target_file}" 2> /dev/null | head -n 1 || true)
  if [[ "${stream_type}" != "video" ]]; then
    log_error "no video stream found"
    return 1
  fi
}

get_video_duration() {
  local target_file="${1:-}"
  local dur=""
  dur=$(ffprobe -v error -show_entries format=duration \
    -of default=noprint_wrappers=1:nokey=1 -- "${target_file}" 2> /dev/null | head -n 1 || true)
  if [[ -z "${dur}" || "${dur}" == "N/A" ]]; then
    dur=$(ffprobe -v error -select_streams v:0 -show_entries stream=duration \
      -of default=noprint_wrappers=1:nokey=1 -- "${target_file}" 2> /dev/null | head -n 1 || true)
  fi
  if [[ -z "${dur}" || "${dur}" == "N/A" || ! "${dur}" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
    printf '0\n'
  else
    printf '%s\n' "${dur}"
  fi
}

has_blurdetect() {
  if [[ "${_HAS_BLURDETECT}" -eq -1 ]]; then
    if grep -q '[[:space:]]blurdetect[[:space:]]' < <(ffmpeg -hide_banner -filters 2> /dev/null); then
      _HAS_BLURDETECT=1
    else
      _HAS_BLURDETECT=0
    fi
  fi
  [[ "${_HAS_BLURDETECT}" -eq 1 ]]
}

format_ts_label() {
  local ts="${1:-0}"
  if [[ "${ts}" == *:* ]]; then
    printf '%s\n' "${ts}"
    return 0
  fi

  awk -v t="${ts}" 'BEGIN {
    sec = t + 0
    if (sec < 0) sec = 0
    if (sec >= 3600) {
      h = int(sec / 3600)
      m = int((sec % 3600) / 60)
      s = int(sec % 60)
      printf "%d:%02d:%02d\n", h, m, s
    } else {
      m = int(sec / 60)
      s = sec - (m * 60)
      printf "%02d:%04.1f\n", m, s
    }
  }'
}

score_metadata_stream() {
  local use_blur="${1:-0}"
  local fallback_default="${2:-0}"

  awk -v use_blur="${use_blur}" -v fallback_default="${fallback_default}" '
    function abs_val(x) { return (x < 0) ? -x : x }
    function clamp(x, lo, hi) {
      if (x < lo) return lo
      if (x > hi) return hi
      return x
    }
    function eval_frame() {
      if (!has_frame || cur_ts == "") return
      if (ylow == "" || yhigh == "" || yavg == "") return

      contrast = (yhigh + 0) - (ylow + 0)
      ya = yavg + 0
      if (!has_fb || contrast > fb_contrast) {
        has_fb = 1
        fb_contrast = contrast
        fb_ts = cur_ts
      }

      if (contrast < 15 || ya < 20 || ya > 240) return

      if (use_blur == 1) {
        if (blur !~ /^[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$/) return
        b = blur + 0
        if (b <= 0) return
        sharpness = 100.0 / (b + 1.0)
      } else {
        yd = (ydif ~ /^[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$/) ? (ydif + 0) : 0
        sharpness = 10.0 / (1.0 + yd / 10.0)
      }

      exposure = clamp(1.0 - (abs_val(ya - 128.0) / 140.0), 0.2, 1.0)
      contrast_w = clamp(contrast / 120.0, 0.2, 1.0)
      s = (sat ~ /^[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$/) ? (sat + 0) : 0
      sat_bonus = 1.0 + ((s / 240.0 > 0.25) ? 0.25 : (s / 240.0))
      score = sharpness * exposure * contrast_w * sat_bonus

      if (!has_best || score > best_score) {
        has_best = 1
        best_score = score
        best_ts = cur_ts
      }
    }
    /^frame:/ {
      eval_frame()
      has_frame = 1
      cur_ts = ""
      yavg = ""; ylow = ""; yhigh = ""; sat = ""; ydif = ""; blur = ""
      if (match($0, /pts_time:[0-9.eE+-]+/)) {
        cur_ts = substr($0, RSTART + 9, RLENGTH - 9)
      }
      next
    }
    /^lavfi\.signalstats\.YAVG=/ { yavg = substr($0, 24); next }
    /^lavfi\.signalstats\.YLOW=/ { ylow = substr($0, 24); next }
    /^lavfi\.signalstats\.YHIGH=/ { yhigh = substr($0, 25); next }
    /^lavfi\.signalstats\.SATAVG=/ { sat = substr($0, 26); next }
    /^lavfi\.signalstats\.YDIF=/ { ydif = substr($0, 24); next }
    /^lavfi\.blur=/ { blur = substr($0, 12); next }
    END {
      eval_frame()
      if (has_best) {
        print best_ts
      } else if (has_fb) {
        print fb_ts
      } else {
        print fallback_default
      }
    }
  '
}

select_best_timestamp() {
  local target_file="${1}"
  local duration="${2:-0}"

  local use_blur=0
  local score_vf="scale=480:-2:flags=fast_bilinear,signalstats,metadata=mode=print:file=-:direct=1"
  if has_blurdetect; then
    use_blur=1
    score_vf="scale=480:-2:flags=fast_bilinear,signalstats,blurdetect,metadata=mode=print:file=-:direct=1"
  fi

  local mid_ts="0"
  mid_ts=$(awk -v d="${duration}" 'BEGIN { printf "%.3f\n", (d > 0) ? d / 2.0 : 0 }')

  { ffmpeg -hide_banner -nostats -copyts -i "${target_file}" \
    -vf "${score_vf}" -f null - 2> /dev/null || true; } \
    | score_metadata_stream "${use_blur}" "${mid_ts}"
}

extract_frame() {
  local target_file="${1:-}"
  local output_file="${2:-}"
  local manual_ts="${3:-}"
  local force_mode="${4:-0}"

  validate_video_file "${target_file}" || return 1

  local dir_name="" file_name="" base=""
  dir_name="$(dirname -- "${target_file}")"
  file_name="$(basename -- "${target_file}")"
  base="${file_name%.*}"

  if [[ -z "${output_file}" ]]; then
    output_file="${dir_name}/${base}.jpg"
  fi

  local out_dir="" out_file="" out_base=""
  out_dir="$(dirname -- "${output_file}")"
  out_file="$(basename -- "${output_file}")"
  out_base="${out_file%.*}"

  if [[ ! -d "${out_dir}" || ! -w "${out_dir}" ]]; then
    log_error "output dir not writable"
    return 1
  fi

  if [[ -e "${output_file}" && "${force_mode}" -eq 0 ]]; then
    log_error "output exists (use -f)"
    return 1
  fi

  local target_ts=""
  if [[ -n "${manual_ts}" ]]; then
    target_ts="${manual_ts}"
  else
    local duration="0"
    duration=$(get_video_duration "${target_file}")
    start_spinner "analyzing video frames"
    target_ts=$(select_best_timestamp "${target_file}" "${duration}")
    cleanup_spinner
  fi

  local temp_file="${out_dir}/.${out_base}.muxrc-temp.jpg"
  CURRENT_TEMP="${temp_file}"
  rm -f -- "${temp_file}" 2> /dev/null || true

  if ! ffmpeg -hide_banner -loglevel error -y \
    -ss "${target_ts}" -i "${target_file}" \
    -frames:v 1 \
    -pix_fmt yuvj420p \
    -q:v 1 -qmin 1 \
    -huffman optimal \
    -f image2 -c:v mjpeg \
    "${temp_file}"; then
    log_error "ffmpeg extraction failed"
    return 1
  fi

  if [[ ! -s "${temp_file}" ]]; then
    log_error "output file missing or empty"
    return 1
  fi

  touch -r "${target_file}" -- "${temp_file}" 2> /dev/null || true

  local out_size=0 out_fmt="" ts_label=""
  out_size=$(stat -c '%s' -- "${temp_file}" 2> /dev/null || wc -c < "${temp_file}")
  out_fmt=$(format_bytes "${out_size}")
  ts_label=$(format_ts_label "${target_ts}")

  if ! mv -f -- "${temp_file}" "${output_file}"; then
    log_error "failed to save output"
    return 1
  fi
  CURRENT_TEMP=""

  if command -v termux-media-scan > /dev/null 2>&1; then
    termux-media-scan -- "${output_file}" > /dev/null 2>&1 || true
  fi

  log_success "saved ${out_fmt} (${ts_label})"
}

extract_batch() {
  local target_dir="${1}"
  local manual_ts="${2:-}"
  local force_mode="${3:-0}"
  local -a video_files=()
  local f=""

  local find_dir="${target_dir}"
  [[ "${find_dir}" == -* ]] && find_dir="./${find_dir}"

  while IFS= read -r -d '' f; do
    video_files+=("${f}")
  done < <(find "${find_dir}" -maxdepth 1 -type f \( -iname "*.mp4" -o -iname "*.mkv" -o -iname "*.mov" -o -iname "*.m4v" -o -iname "*.avi" -o -iname "*.webm" \) -print0 2> /dev/null | sort -z)

  local total=${#video_files[@]}
  if [[ "${total}" -eq 0 ]]; then
    log_info "no supported videos found"
    return 0
  fi

  if ! prompt_confirm "extract ${total} frames?" "N"; then
    log_warn "aborted"
    return 1
  fi

  local idx=0 ok=0 skipped=0 failed=0
  local v_dir="" v_name="" v_base="" out_jpg="" short_name=""
  for f in "${video_files[@]}"; do
    idx=$((idx + 1))
    v_dir="$(dirname -- "${f}")"
    v_name="$(basename -- "${f}")"
    v_base="${v_name%.*}"
    out_jpg="${v_dir}/${v_base}.jpg"

    if [[ -e "${out_jpg}" && "${force_mode}" -eq 0 ]]; then
      short_name=$(format_truncate "${v_base}.jpg" 21)
      log_warn "skip existing: ${short_name}"
      skipped=$((skipped + 1))
      continue
    fi

    short_name=$(format_truncate "${v_name}" 26)
    log_info "[${idx}/${total}] ${short_name}"
    if extract_frame "${f}" "${out_jpg}" "${manual_ts}" "${force_mode}"; then
      ok=$((ok + 1))
    else
      failed=$((failed + 1))
    fi
  done

  if [[ "${failed}" -eq 0 ]]; then
    log_success "done: ${ok} ok, ${skipped} skip"
  else
    log_warn "batch failed: ${failed} file(s)"
    return 1
  fi
}

main() {
  local target=""
  local output_file=""
  local manual_ts=""
  local force_mode=0
  local stop_opts=0

  while [[ $# -gt 0 ]]; do
    if ((stop_opts == 0)); then
      case "$1" in
        -h | --help)
          usage
          exit 0
          ;;
        -o | --output)
          shift
          if [[ $# -eq 0 ]]; then
            log_error "missing output path"
            exit 1
          fi
          output_file="$1"
          ;;
        --output=*)
          output_file="${1#*=}"
          if [[ -z "${output_file}" ]]; then
            log_error "missing output path"
            exit 1
          fi
          ;;
        -t | --time)
          shift
          if [[ $# -eq 0 ]]; then
            log_error "missing timestamp value"
            exit 1
          fi
          manual_ts="$1"
          ;;
        --time=*)
          manual_ts="${1#*=}"
          if [[ -z "${manual_ts}" ]]; then
            log_error "missing timestamp value"
            exit 1
          fi
          ;;
        -f | --force)
          force_mode=1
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
    log_error "usage: media frame <path>"
    exit 1
  fi

  if [[ -n "${manual_ts}" ]]; then
    validate_timestamp "${manual_ts}" || exit 1
  fi

  validate_target_readable "${target}" || exit 1
  check_dependencies || exit 1
  require_non_root || exit 1

  if [[ -d "${target}" ]]; then
    if [[ -n "${output_file}" ]]; then
      log_error "cannot use -o with directory"
      exit 1
    fi
    extract_batch "${target}" "${manual_ts}" "${force_mode}"
  elif [[ -f "${target}" ]]; then
    extract_frame "${target}" "${output_file}" "${manual_ts}" "${force_mode}"
  else
    log_error "unsupported target type"
    exit 1
  fi
}

main "$@"
