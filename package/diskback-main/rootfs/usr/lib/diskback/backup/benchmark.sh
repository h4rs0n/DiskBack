# SPDX-License-Identifier: GPL-2.0-or-later

f_test_compression()
(
  local compression=${1:-None} level=$2 description workdir run output_bytes
  local sample_mib=256 runs=3 total_output=0 sample_bytes result
  local -a compressor

  if [[ $compression == None ]]; then
    f_msgbox "COMPRESSION BENCHMARK" "Select a compression algorithm in the Compression menu first."
    return
  fi
  if ! backup_compressor "$compression" "$level" compressor; then
    f_msgbox "COMPRESSION BENCHMARK FAILED" "Check the current compression settings."
    return 1
  fi
  description=$(f_compression_summary "$compression" "$level")
  f_yesno "COMPRESSION BENCHMARK" \
    "Compression: $description\nSample: $sample_mib MiB of mixed data in RAM\nRuns: $runs\n\nStart the CPU compression test?" || return 0

  if ! workdir=$(mktemp -d /tmp/dbak-benchmark.XXXXXXXX); then
    f_msgbox "COMPRESSION BENCHMARK FAILED" "Could not create the working directory."
    return 1
  fi
  trap 'rm -rf -- "$workdir"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  set -o pipefail
  export LC_ALL=C
  local TIMEFORMAT='%3R %3U %3S'

  "$DIALOG" --backtitle "$backtitle" --title "COMPRESSION BENCHMARK RUNNING" \
    --infobox "Preparing the sample and testing $description..." 0 0
  if ! dbak-benchmark-sample >"$workdir/sample" 2>"$workdir/error" ||
     ! sample_bytes=$(wc -c <"$workdir/sample") ||
     (( sample_bytes != sample_mib * 1048576 )); then
    f_msgbox "COMPRESSION BENCHMARK FAILED" \
      "Could not prepare the $sample_mib MiB sample.\n\n$(<"$workdir/error")"
    return 1
  fi

  for ((run = 1; run <= runs; run++)); do
    # Time the compressor and count its output without saving the compressed data.
    if ! output_bytes=$(
      { time "${compressor[@]}" <"$workdir/sample" 2>"$workdir/error"; } \
        2>>"$workdir/timing" | wc -c
    ) || (( output_bytes == 0 )); then
      f_msgbox "COMPRESSION BENCHMARK FAILED" \
        "Could not compress the sample with $description.\n\n$(<"$workdir/error")"
      return 1
    fi
    total_output=$((total_output + output_bytes))
  done

  result=$(awk -v runs="$runs" -v mib="$sample_mib" -v bytes="$sample_bytes" -v output="$total_output" '
    NF == 3 { elapsed += $1; cpu += $2 + $3; measured++ }
    END {
      if (measured != runs) exit 1
      printf "Elapsed time: %.3f s\nCPU time (user + system): %.3f s\n", elapsed, cpu
      if (elapsed > 0) {
        printf "Input throughput: %.2f MiB/s\n", runs * mib / elapsed
        printf "Average CPU usage: %.1f%% (one core = 100%%)\n", 100 * cpu / elapsed
      } else {
        print "Input throughput and CPU usage: elapsed time below timer resolution"
      }
      printf "Compressed size: %.0f bytes (%.2f%% of original)\n", output / runs, 100 * output / (runs * bytes)
    }
  ' "$workdir/timing") || {
    f_msgbox "COMPRESSION BENCHMARK FAILED" "Could not read the compression timings."
    return 1
  }
  result=${result//$'\n'/\\n}
  f_msgbox "COMPRESSION BENCHMARK RESULTS" "$description\nSample: $sample_mib MiB in RAM, $runs runs\n\n$result"
)
