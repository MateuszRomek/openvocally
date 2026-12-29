#!/bin/bash
# Synthesizes fixtures/*.wav from fixtures/fixtures.tsv with `say` (16 kHz mono PCM16).
# Usage: scripts/latency/model-bench/make-fixtures.sh [--help] [id...]
set -euo pipefail

if [[ "${1:-}" == "--help" ]]; then
  cat <<'EOF'
Usage: scripts/latency/model-bench/make-fixtures.sh [id...]

Regenerates the bench's own fixtures, or only the ones named, from fixtures/fixtures.tsv with
macOS speech synthesis, encoded as 16 kHz mono PCM16 WAV. after_s appends that many seconds of digital
silence. The voice `noise` makes 3 s of seeded pink noise with no speech. Voices joined
with a comma take turns on the parts of the text between " | ". The committed WAVs
are the source of truth; voices change between macOS releases.
EOF
  exit 0
fi

here="$(cd "$(dirname "$0")" && pwd)"
out="$here/fixtures"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
encode=(-ar 16000 -ac 1 -c:a pcm_s16le -map_metadata -1 -fflags +bitexact -flags:a +bitexact)

tail -n +2 "$out/fixtures.tsv" | while IFS=$'\t' read -r id voice after text; do
  [[ $# -eq 0 || " $* " == *" $id "* ]] || continue
  if [[ "$voice" == noise ]]; then
    ffmpeg -nostdin -v error -y -f lavfi -i "anoisesrc=color=pink:amplitude=0.05:seed=1:duration=3" \
      "${encode[@]}" "$out/$id.wav"
  else
    IFS=, read -ra voices <<<"$voice"
    inputs=()
    count=0
    while IFS= read -r part; do
      say -v "${voices[count % ${#voices[@]}]}" -o "$work/$id-$count.aiff" "$part"
      inputs+=(-i "$work/$id-$count.aiff")
      count=$((count + 1))
    done < <(awk '{ gsub(/ \| /, "\n"); print }' <<<"$text")
    ffmpeg -nostdin -v error -y "${inputs[@]}" -filter_complex "concat=n=$count:v=0:a=1,apad=pad_dur=$after" \
      "${encode[@]}" "$out/$id.wav"
  fi
  printf '%s %ss\n' "$id.wav" "$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out/$id.wav")"
done
