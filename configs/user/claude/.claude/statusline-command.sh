#!/usr/bin/env bash
input=$(cat)
model=$(echo "$input" | jq -r '.model.display_name // "?"')
effort=$(echo "$input" | jq -r '.effort.level // empty')
ctx=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
five=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
week=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')

cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // empty')
cwd="${cwd/#"$HOME"/"~"}"

out="$model"
[ -n "$effort" ] && out="$out $effort"

if [ -n "$ctx" ]; then
  pct=$(printf '%.0f' "$ctx")
  width=10
  filled=$(( pct * width / 100 ))
  [ "$filled" -gt "$width" ] && filled=$width
  bar=""
  for ((i=0; i<width; i++)); do
    if [ "$i" -lt "$filled" ]; then bar="${bar}█"; else bar="${bar}░"; fi
  done
  out="$out | $bar ${pct}%"
else
  out="$out | ░░░░░░░░░░ 0%"
fi

usage=""
cyan=$'\033[36m'; mag=$'\033[38;5;78m'; rst=$'\033[0m'; b=$'\033[1m'; nb=$'\033[22m'
five_reset=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
week_reset=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // empty')
if [ -n "$five" ]; then
  usage="session $(printf '%.0f' "$five")%"
  [ -n "$five_reset" ] && usage="$usage (resets $(date -d "@$five_reset" '+%a %H:%M'))"
  usage="${usage}${rst}"
fi
if [ -n "$week" ]; then
  w="week $(printf '%.0f' "$week")%"
  [ -n "$week_reset" ] && w="$w (resets $(date -d "@$week_reset" '+%a %b %d %H:%M'))"
  w="${w}${rst}"
  if [ -n "$usage" ]; then usage="$usage | $w"; else usage="$w"; fi
fi
[ -n "$usage" ] && out="$out | $usage"
[ -n "$cwd" ] && out="$out | $cwd"

printf '%s\n' "$out"
