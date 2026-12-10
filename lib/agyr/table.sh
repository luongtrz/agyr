table_dash() { local s; printf -v s "%*s" "$1" ""; echo -n "${s// /─}"; }

use_color() {
  case "${AGYR_COLOR:-auto}" in always) return 0 ;; never) return 1 ;; *) [ -t 1 ] && [ -z "${NO_COLOR:-}" ] ;; esac
}

init_table_colors() {
  G=""; Y=""; R=""; Z=""; BG_ALT=""; ALL_RST=""
  if use_color; then
    G=$'\033[32m'; Y=$'\033[33m'; R=$'\033[31m'; Z=$'\033[39m'
    ALL_RST=$'\033[0m'
    case "${COLORFGBG:-}" in
      *";15"|"0;"*) BG_ALT=$'\033[48;5;254m' ;;
      *) BG_ALT=$'\033[48;5;236m' ;;
    esac
  fi
  if [ "${1:-0}" -gt 0 ] && [ "${1:-0}" -lt 30 ]; then G=""; Y=""; R=""; Z=""; ALL_RST=""; fi
}

term_width_known() {
  if [ -n "${AGYR_RESPONSIVE:-}" ] || [ "${1:-}" = "1" ] || [ -t 1 ]; then
    local w="${AGYR_COLUMNS:-${COLUMNS:-}}"
    if [ -z "$w" ] || [ "$w" -le 0 ] 2>/dev/null; then w="$(tput cols 2>/dev/null || echo 0)"; fi
    if [ -z "$w" ] || [ "$w" -le 0 ] 2>/dev/null; then w="$(stty size 2>/dev/null | awk '{print $2}')"; fi
    if [ -z "$w" ] || [ "$w" -le 0 ] 2>/dev/null; then w="$(stty size < /dev/tty 2>/dev/null | awk '{print $2}')"; fi
    echo "${w:-0}"
  else
    echo 0
  fi
}

wrap_text() {
  local line="$1" tw="${2:-${tw:-0}}"
  if [ "$tw" -le 0 ] || [ "${#line}" -le "$tw" ]; then echo "$line"; return; fi
  if [ "$tw" -lt 30 ]; then echo "${line:0:$tw}"; return; fi
  fold -s -w "$tw" <<<"$line" | sed 's/[ \t]*$//'
}

build_frame() {
  local sep="" title w d s
  top="┌"; mid="├"; bot="└"; hdr="│"
  while [ $# -gt 0 ]; do
    title="$1"; w="$2"; shift 2
    d=$((w + 2)); printf -v s "%*s" "$d" ""; s="${s// /─}"
    if [ -n "$sep" ]; then top+="┬$s"; mid+="┼$s"; bot+="┴$s"; else top+="$s"; mid+="$s"; bot+="$s"; fi
    hdr+="$(printf ' %-*s │' "$w" "$title")"; sep=1
  done
  top+="┐"; mid+="┤"; bot+="┘"
}

print_hidden_note() {
  local cmd="$1" ch="$2" ah="$3" tw="$4"
  if [ "$ch" -eq 1 ] && [ "$ah" -eq 1 ]; then
    wrap_text "(Note: Argon and Claude columns hidden to fit terminal width ${tw}. Use 'agyr $cmd -w' to show all)" "$tw"
  elif [ "$ch" -eq 1 ]; then
    wrap_text "(Note: Claude columns hidden to fit terminal width ${tw}. Use 'agyr $cmd -w' to show all)" "$tw"
  elif [ "$ah" -eq 1 ]; then
    wrap_text "(Note: Argon columns hidden to fit terminal width ${tw}. Use 'agyr $cmd -w' to show all)" "$tw"
  fi
}

print_tier_note() {
  local cmd="$1" tier="$2" wide="$3" tw="$4" hint=""
  [ "$wide" = 0 ] && hint=". Use 'agyr $cmd -w' to show all"
  if [ "$tier" -eq 2 ]; then wrap_text "(Note: compact layout to fit terminal width ${tw}${hint})" "$tw"
  elif [ "$tier" -eq 3 ]; then wrap_text "(Note: one block per account to fit terminal width ${tw}${hint})" "$tw"; fi
}

print_footer() {
  local msg="$1" leg="$2" tw="${3:-0}"
  if [ "$tw" -le 0 ] || [ $((${#msg} + 3 + ${#leg})) -le "$tw" ]; then
    wrap_text "$msg   $leg" "$tw"
  else
    wrap_text "$msg" "$tw"; wrap_text "$leg" "$tw"
  fi
}

acct_status() {
  local n="$1" g5="$2" g5r="$3" gw="$4" gwr="$5" failed="$6" t="$7" until
  until="$(cooldown_until "$n")"
  if [[ "$failed" == *" $n "* ]]; then st="measure failed (token expired or agy error)"; sc="$R"
  elif [ -n "$gw" ] && [ "$gw" -eq 0 ] && [ "$gwr" -gt "$t" ]; then st="weekly limit reached, $(fmt_dur $((gwr - t))) left"; sc="$R"
  elif [ "$until" -gt "$t" ]; then st="cooldown, $(fmt_dur $((until - t))) left"; sc="$R"
  elif [ -z "$gw" ]; then st="not measured"; sc="$Y"
  elif { [ -n "$g5" ] && [ "$g5" != -1 ] && [ "$g5r" -le "$t" ]; } || [ "$gwr" -le "$t" ]; then st="stale, past reset time"; sc="$Y"
  elif { [ -n "$g5" ] && [ "$g5" != -1 ] && [ "$g5" -le 10 ]; } || [ "$gw" -le 10 ]; then st="low"; sc="$R"
  else st="ready"; sc="$G"; fi
}

# Print the table from state. $1 = failed accounts, $2 = live, $3 = wide, $4 = explicit Claude flag.
print_table() {
  local failed=" $1 " live="$2" is_wide="$3" want_claude="$4" t cur n g5 g5r gw gwr at until st sc oldest=0
  t="$(now)"; cur="$(real_owner)"

  local STATE_LOADED=1
  local -A s_locked=() s_cooldown=() q_has=()
  local -A q_g5=() q_g5r=() q_gw=() q_gwr=() q_at=()
  local -A q_c5=() q_c5r=() q_cw=() q_cwr=()
  local show_c5=0 show_cw=0

  if [ -f "$STATE" ]; then
    local first_line=1 c_n c_is_l c_cd c_has_q c_g5 c_g5r c_gw c_gwr c_at c_c5 c_c5r c_cw c_cwr
    while IFS=$'\t' read -r c_n c_is_l c_cd c_has_q c_g5 c_g5r c_gw c_gwr c_at c_c5 c_c5r c_cw c_cwr; do
      if [ "$first_line" = 1 ]; then
        first_line=0
        if [ "$is_wide" = 1 ] || [ "$want_claude" = 1 ]; then
          show_c5="$c_n"
          show_cw="$c_is_l"
        fi
        continue
      fi
      [ -n "$c_n" ] || continue
      [ "$c_is_l" = 1 ] && s_locked["$c_n"]=1 || :
      [ "$c_cd" != 0 ] && s_cooldown["$c_n"]="$c_cd" || :
      if [ "$c_has_q" = 1 ]; then
        q_has["$c_n"]=1
        [ "$c_g5" != "-" ] && q_g5["$c_n"]="$c_g5" || :
        q_g5r["$c_n"]="$c_g5r"
        [ "$c_gw" != "-" ] && q_gw["$c_n"]="$c_gw" || :
        q_gwr["$c_n"]="$c_gwr"
        q_at["$c_n"]="$c_at"
        [ "$c_c5" != "-" ] && q_c5["$c_n"]="$c_c5" || :
        q_c5r["$c_n"]="$c_c5r"
        [ "$c_cw" != "-" ] && q_cw["$c_n"]="$c_cw" || :
        q_cwr["$c_n"]="$c_cwr"
      fi
    done < <(jq -r '
      (
        [
          ([.quota[]? | select(.c5 != null)] | length),
          ([.quota[]? | select(.cw != null)] | length)
        ] | @tsv
      ),
      (
        ((.quota // {}) | if type == "object" then . else {} end) as $q |
        ((.locked // {}) | if type == "object" then . else {} end) as $l |
        ((.cooldown // {}) | if type == "object" then . else {} end) as $c |
        (
          ($q | keys) + ($l | keys) + ($c | keys) | unique
        )[] as $n |
        [
          $n,
          (if $l[$n] == true then 1 else 0 end),
          ($c[$n] // 0),
          (if $q[$n] != null then 1 else 0 end),
          ($q[$n].g5 // "-"),
          ($q[$n].g5r // 0),
          ($q[$n].gw // "-"),
          ($q[$n].gwr // 0),
          ($q[$n].at // 0),
          ($q[$n].c5 // "-"),
          ($q[$n].c5r // 0),
          ($q[$n].cw // "-"),
          ($q[$n].cwr // 0)
        ] | @tsv
      )
    ' "$STATE" 2>/dev/null || true)
  fi

  local acct_g=1 acct_nw=14 acct_w base_w an mk max_nl=0
  while read -r an; do
    [ -n "$an" ] || continue
    [ "${#an}" -gt "$max_nl" ] && max_nl=${#an}
    [ "${#an}" -gt "$acct_nw" ] && acct_nw=${#an}
    if is_locked "$an"; then
      if [ "$an" = "$cur" ]; then acct_g=3; elif [ "$acct_g" -lt 2 ]; then acct_g=2; fi
    fi
  done < <(slots)
  acct_w=$((acct_g + 1 + acct_nw))
  base_w=$((77 + acct_w - 16))

  pct() { # $1 = % left: <=10 red, <=40 yellow, otherwise green
    local c="$G"
    if [ "$1" -le 10 ]; then c="$R"; elif [ "$1" -le 40 ]; then c="$Y"; fi
    printf '%s%3s%%%s' "$c" "$1" "$Z"
  }
  quota_unavailable() { # $1 = % left, $2 = reset epoch, $3 = allow epoch 0 as no reset scheduled
    [ -z "$1" ] || { [ "$2" -le "$t" ] && [ "$2:${3:-}" != "0:no-reset" ]; }
  }
  cell() { # $1 = % left (-1 = limit disabled), $2 = reset epoch, $3 = optional no-reset flag
    local reset=""
    if [ "$1" = -1 ]; then printf '%4s  %-19s' 'off' ''
    elif quota_unavailable "$@"; then printf '%4s  %-19s' '-' ''
    else
      if [ "$2" -ne 0 ]; then reset="$(fmt_time "$2")"; fi
      printf '%s  %-19s' "$(pct "$1")" "$reset"
    fi
  }
  cell_compact() { # same arguments as cell
    local reset=""
    if [ "$1" = -1 ]; then printf '%4s  %-10s' 'off' ''
    elif quota_unavailable "$@"; then printf '%4s  %-10s' '-' ''
    else
      if [ "$2" -ne 0 ]; then reset="$(fmt_short_time "$2")"; fi
      printf '%s %-11s' "$(pct "$1")" "$reset"
    fi
  }

  local is_tty=0; [ -t 1 ] && is_tty=1
  local tw; tw="$(term_width_known "$is_tty")"
  local G Y R Z BG_ALT ALL_RST
  init_table_colors "$tw"

  local claude_hidden=0
  local status_dash=45 status_pad=43
  local layout_tier=1 # 1: full, 2: compact, 3: vertical

  if [ "$tw" -gt 0 ]; then
    while :; do
      local num_extra=0
      [ "$show_c5" -gt 0 ] && num_extra=$((num_extra + 1)) || :
      [ "$show_cw" -gt 0 ] && num_extra=$((num_extra + 1)) || :
      local extra_w=$((num_extra * 28))
      if [ "$tw" -ge $((base_w + extra_w + 45)) ]; then
        status_dash=45; layout_tier=1; break
      elif [ "$tw" -ge $((base_w + extra_w + 16)) ]; then
        status_dash=$((tw - base_w - extra_w)); layout_tier=1; break
      elif [ "$is_wide" = 1 ]; then
        layout_tier=2; break
      elif [ "$show_c5" -gt 0 ] || [ "$show_cw" -gt 0 ]; then
        claude_hidden=1; show_c5=0; show_cw=0
      else
        layout_tier=2; break
      fi
    done

    if [ "$layout_tier" -eq 2 ]; then
      local comp_extra=0
      [ "$is_wide" = 1 ] && comp_extra="$num_extra"
      local avail_content=$((tw - (2 + comp_extra) * 19 - 5 - acct_g - 1))
      if [ "$avail_content" -ge 16 ]; then
        local full_acct_nw="$acct_nw"
        if [ $((full_acct_nw + 45)) -le "$avail_content" ]; then
          status_dash=45
        elif [ $((full_acct_nw + 8)) -le "$avail_content" ]; then
          status_dash=$((avail_content - full_acct_nw))
        else
          status_dash=8; acct_nw=$((avail_content - 8))
        fi
        acct_w=$((acct_g + 1 + acct_nw))
      else
        layout_tier=3
      fi
    fi
    status_pad=$((status_dash - 2))
  fi

  local any_locked=0
  local -a tot_rem=(0 0 0 0) tot_cap=(0 0 0 0) tot_active_cap=(0 0 0 0) tot_rate_used=(0 0 0 0)
  local -a tot_wall_el=(0 0 0 0) tot_wleft_num=(0 0 0 0) tot_wleft_den=(0 0 0 0)
  local -a tot_min_left=(0 0 0 0)

  fmt_pace_dur() {
    local s="$1"
    if [ "$s" -ge 86400 ]; then
      local d=$((s / 86400)) h=$(((s % 86400) / 3600))
      if [ "$h" -gt 0 ]; then printf '%dd%dh' "$d" "$h"; else printf '%dd' "$d"; fi
    elif [ "$s" -ge 3600 ]; then
      local h=$((s / 3600)) m=$(((s % 3600) / 60))
      if [ "$m" -gt 0 ]; then printf '%dh%dm' "$h" "$m"; else printf '%dh' "$h"; fi
    elif [ "$s" -ge 60 ]; then
      printf '%dm' $((s / 60))
    else
      printf '<1m'
    fi
  }

  pool_accum_metric() {
    local idx="$1" val="$2" rst="$3" win="$4" nr="${5:-}"
    if [ "$val" = -1 ]; then
      tot_cap[$idx]=$((tot_cap[$idx] + 100))
      return
    fi
    if quota_unavailable "$val" "$rst" "$nr"; then return; fi
    tot_rem[$idx]=$((tot_rem[$idx] + val))
    tot_cap[$idx]=$((tot_cap[$idx] + 100))
    tot_active_cap[$idx]=$((tot_active_cap[$idx] + 100))
    if [ "$rst" -gt "$t" ]; then
      local used_i=$((100 - val))
      local left_i=$((rst - t))
      local el_i=$((win - left_i))
      [ "$el_i" -lt 0 ] && el_i=0
      [ "$el_i" -gt "$win" ] && el_i="$win"
      if [ "${tot_min_left[$idx]}" -eq 0 ] || [ "$left_i" -lt "${tot_min_left[$idx]}" ]; then
        tot_min_left[$idx]="$left_i"
      fi
      tot_rate_used[$idx]=$((tot_rate_used[$idx] + used_i))
      if [ "$used_i" -gt 0 ] && [ "$el_i" -gt "${tot_wall_el[$idx]}" ]; then
        tot_wall_el[$idx]="$el_i"
      fi
      if [ "$val" -gt 0 ]; then
        tot_wleft_num[$idx]=$((tot_wleft_num[$idx] + val * left_i))
        tot_wleft_den[$idx]=$((tot_wleft_den[$idx] + val))
      fi
    fi
  }

  pool_accum_slot() {
    local slot="$1" slot_g5="$2" slot_g5r="$3" slot_gw="$4" slot_gwr="$5"
    [ -n "${q_has["$slot"]:-}" ] && [[ "$failed" != *" $slot "* ]] && { [ -n "$slot_g5" ] || [ -n "$slot_gw" ]; } || return 0
    if [ "$slot_g5" = -1 ]; then
      [ "$slot_gwr" -gt "$t" ] && pool_accum_metric 0 -1 0 18000 || :
    elif [ -n "$slot_g5" ]; then
      pool_accum_metric 0 "$slot_g5" "$slot_g5r" 18000
    fi
    pool_accum_metric 1 "$slot_gw" "$slot_gwr" 604800
    [ "$show_c5" -gt 0 ] && pool_accum_metric 2 "${q_c5["$slot"]:-}" "${q_c5r["$slot"]:-0}" 18000 no-reset || :
    [ "$show_cw" -gt 0 ] && pool_accum_metric 3 "${q_cw["$slot"]:-}" "${q_cwr["$slot"]:-0}" 604800 || :
  }

  pool_pace_eval() {
    local idx="$1"
    local rem="${tot_rem[$idx]}" cap="${tot_cap[$idx]}" active_cap="${tot_active_cap[$idx]}"
    local r_used="${tot_rate_used[$idx]}" wall="${tot_wall_el[$idx]}"
    local wn="${tot_wleft_num[$idx]}" wd="${tot_wleft_den[$idx]}"
    local min_left="${tot_min_left[$idx]}"
    local win=18000 unit="h" unit_secs=3600
    if [ "$idx" -eq 1 ] || [ "$idx" -eq 3 ]; then win=604800; unit="d"; unit_secs=86400; fi
    pace_kind="none" pace_full="no data" pace_short="n/a" pace_dur="" pace_detail=""
    [ "$cap" -gt 0 ] || return 0
    local used=$((cap - rem))
    local burn_str="${r_used}%"
    if [ "$active_cap" -gt 0 ]; then
      local burn_pct=$(((r_used * 100 + active_cap / 2) / active_cap))
      if [ "$active_cap" -eq "$cap" ]; then
        burn_str="${r_used}%/${cap}% (${burn_pct}%)"
      else
        burn_str="${r_used}%/${active_cap}% (${burn_pct}% of active)"
      fi
    fi
    if [ "$rem" -eq 0 ]; then
      pace_kind="depleted"; pace_full="depleted"; pace_short="0%"
      if [ "$min_left" -gt 0 ]; then
        pace_detail="100% used -> depleted (earliest reset in $(fmt_pace_dur "$min_left"))"
      else
        pace_detail="100% used -> depleted"
      fi
      return 0
    fi
    if [ "$used" -eq 0 ] || [ "$r_used" -eq 0 ]; then
      pace_kind="idle"; pace_full="idle"; pace_short="idle"
      pace_detail="0% used -> idle (won't finish before reset)"
      return 0
    fi
    if [ "$wall" -le 0 ]; then
      pace_kind="started"; pace_full="just started"; pace_short="start"
      pace_detail="${burn_str} used -> window just started (too early for pace)"
      return 0
    fi
    if [ "$wd" -le 0 ]; then
      pace_kind="no_reset"; pace_full="no reset time"; pace_short="n/a"
      return 0
    fi
    local wleft=$((wn / wd))
    if [ "$wleft" -le 0 ]; then
      pace_kind="past"; pace_full="past reset"; pace_short="past"
      return 0
    fi
    local rate=$(((r_used * unit_secs + wall / 2) / wall))
    local rate_str="~${rate}%/${unit}"
    [ "$rate" -eq 0 ] && rate_str="<1%/${unit}"
    local wall_d wleft_d
    wall_d="$(fmt_pace_dur "$wall")"
    wleft_d="$(fmt_pace_dur "$wleft")"
    if [ $((rem * wall)) -le $((r_used * wleft)) ]; then
      local eta=$(((rem * wall + r_used / 2) / r_used))
      local early=$((wleft - eta))
      pace_dur="$(fmt_pace_dur "$eta")"
      pace_kind="finish"
      pace_full="out in ~${pace_dur}"
      pace_short="out~${pace_dur}"
      pace_detail="${burn_str} used in ${wall_d} (${rate_str}) -> runs out in ~${pace_dur} (~$(fmt_pace_dur "$early") before reset in ${wleft_d})"
    else
      local proj=$(((r_used * wleft + wall / 2) / wall))
      local spare=$((rem - proj))
      [ "$spare" -lt 0 ] && spare=0
      local sp_pct=$(((spare * 100 + cap / 2) / cap))
      pace_kind="spare"
      pace_full="~${sp_pct}% left"
      pace_short="~${sp_pct}%lft"
      pace_detail="${burn_str} used in ${wall_d} (${rate_str}) -> ~${spare}%/${cap}% (~${sp_pct}%) left at reset in ${wleft_d} (won't finish before reset)"
    fi
  }

  total_status_build() {
    local pad="$1"
    local pace_kind pace_full pace_short pace_dur pace_detail
    pool_pace_eval 0; local k5="$pace_kind" f5="$pace_full" s5="$pace_short" d5="$pace_dur"
    pool_pace_eval 1; local kw="$pace_kind" fw="$pace_full" sw="$pace_short" dw="$pace_dur"
    tot_sc="$Y"
    if [ "$k5" = depleted ] && [ "$kw" = depleted ]; then tot_sc="$R"
    elif [ "$k5" = finish ] || [ "$kw" = finish ]; then tot_sc="$G"
    fi

    local full=""
    if [ "$k5" = none ] && [ "$kw" = none ]; then
      full="no data"
    elif [ "$k5" = idle ] && [ "$kw" = idle ]; then
      full="idle (0% used)"
    elif [ "$k5" = depleted ] && [ "$kw" = depleted ]; then
      full="depleted (100% used)"
    elif [ "$k5" = finish ] && [ "$kw" = finish ]; then
      full="5H: out ~${d5} | WK: out ~${dw} (<rst)"
    elif [ "$k5" = spare ] && [ "$kw" = spare ]; then
      full="5H: ${f5} | WK: ${fw} (at reset)"
    elif [ "$k5" = finish ] && [ "$kw" = spare ]; then
      full="5H: out in ~${d5} | WK: ${fw} at rst"
    elif [ "$kw" = finish ] && [ "$k5" = spare ]; then
      full="5H: ${f5} at rst | WK: out in ~${dw}"
    else
      full="5H: ${f5} | WK: ${fw}"
      if { [ "$k5" = spare ] || [ "$kw" = spare ]; } && [ $((${#full} + 11)) -le "$pad" ]; then
        full+=" (at reset)"
      fi
    fi

    if [ "$pad" -le 0 ] || [ "${#full}" -le "$pad" ]; then
      tot_st="$full"
      return
    fi
    local mid="5H: ${f5/out in /out } | WK: ${fw/out in /out }"
    if [ "${#mid}" -le "$pad" ]; then
      tot_st="$mid"
      return
    fi
    local compact="5H:${s5} WK:${sw}"
    if [ "${#compact}" -le "$pad" ]; then
      tot_st="$compact"
    elif [ "$pad" -gt 1 ]; then
      tot_st="${compact:0:$((pad - 1))}…"
    else
      tot_st="${compact:0:$pad}"
    fi
  }

  print_pace_notes() {
    local idx lbl pace_kind pace_full pace_short pace_dur pace_detail
    for idx in 0 1; do
      [ "${tot_cap[$idx]}" -gt 0 ] || continue
      if [ "$idx" -eq 0 ]; then lbl="5H"; else lbl="WK"; fi
      pool_pace_eval "$idx"
      [ -n "$pace_detail" ] && wrap_text "Pace ${lbl}: ${pace_detail}" "$tw" || :
    done
  }

  format_total_cell() {
    local idx="$1" col_w="$2" tier="$3"
    local rem="${tot_rem[$idx]}" cap="${tot_cap[$idx]}"
    if [ "$cap" -eq 0 ]; then
      if [ "$tier" -eq 2 ]; then printf '%4s  %-10s' '-' ''; else printf '%4s  %-19s' '-' ''; fi
      return
    fi
    local used_pct=$((((cap - rem) * 100 + cap / 2) / cap))
    local avg_rem=$((100 - used_pct))
    local c="$G"
    if [ "$avg_rem" -le 10 ]; then c="$R"; elif [ "$avg_rem" -le 40 ]; then c="$Y"; fi
    local txt
    if [ "$tier" -eq 2 ]; then
      txt="${rem}% ${used_pct}% used"
      [ "${#txt}" -gt "$col_w" ] && txt="${rem}% ${used_pct}%u"
    else
      txt="${rem}%/${cap}% (${used_pct}% used)"
      [ "${#txt}" -gt "$col_w" ] && txt="${rem}%/${cap}% (${used_pct}%)"
    fi
    [ "${#txt}" -gt "$col_w" ] && txt="${txt:0:$((col_w - 1))}…"
    printf '%s%-*s%s' "$c" "$col_w" "$txt" "$Z"
  }

  if [ "$layout_tier" -le 2 ]; then
    local cell_fn="cell" col_quota_w=25
    if [ "$layout_tier" -eq 2 ]; then cell_fn="cell_compact"; col_quota_w=16; fi

    local cols=( "ACCOUNT" "$acct_w" "GEMINI 5H" "$col_quota_w" "GEMINI WEEK" "$col_quota_w" )
    [ "$show_c5" -gt 0 ] && cols+=( "CLAUDE 5H" "$col_quota_w" ) || :
    [ "$show_cw" -gt 0 ] && cols+=( "CLAUDE WEEK" "$col_quota_w" ) || :
    cols+=( "STATUS" "$status_pad" )

    local top mid bot hdr
    build_frame "${cols[@]}"
    echo "$top"; echo "$hdr"; echo "$mid"

    local row_idx=0 snap ncell
    while read -r n; do
      local row_bg=""
      [ $((row_idx % 2)) -eq 1 ] && row_bg="$BG_ALT"
      row_idx=$((row_idx + 1))
      g5=""; g5r=0; gw=""; gwr=0; at=0
      if [ -n "${q_has["$n"]:-}" ]; then
        g5="${q_g5["$n"]:-}"
        g5r="${q_g5r["$n"]:-0}"
        gw="${q_gw["$n"]:-}"
        gwr="${q_gwr["$n"]:-0}"
        at="${q_at["$n"]:-0}"
      fi
      if [[ "$failed" == *" $n "* ]]; then g5=""; gw=""; fi
      if { [ -n "$g5" ] || [ -n "$gw" ]; } && { [ "$oldest" -eq 0 ] || [ "$at" -lt "$oldest" ]; }; then oldest=$at; fi
      acct_status "$n" "$g5" "$g5r" "$gw" "$gwr" "$failed" "$t"
      pool_accum_slot "$n" "$g5" "$g5r" "$gw" "$gwr"

      mk=""
      [ "$n" = "$cur" ] && mk="*"
      if is_locked "$n"; then mk+="!!"; any_locked=1; fi
      local an_disp="$n"
      [ "${#an_disp}" -gt "$acct_nw" ] && an_disp="${an_disp:0:$((acct_nw - 1))}…"
      printf -v ncell '%-*s %s' "$acct_g" "$mk" "$an_disp"

      local extra=""
      [ "$show_c5" -gt 0 ] && extra+=" │ $($cell_fn "${q_c5["$n"]:-}" "${q_c5r["$n"]:-0}" no-reset)" || :
      [ "$show_cw" -gt 0 ] && extra+=" │ $($cell_fn "${q_cw["$n"]:-}" "${q_cwr["$n"]:-0}")" || :

      local st_disp="$st"
      [ "${#st}" -gt "$status_pad" ] && st_disp="${st:0:$((status_pad - 1))}…"
      printf '%s│ %-*s │ %s │ %s%s │ %s%-*s%s │%s\n' "$row_bg" "$acct_w" "$ncell" "$($cell_fn "$g5" "$g5r")" "$($cell_fn "$gw" "$gwr")" "$extra" "$sc" "$status_pad" "$st_disp" "$Z" "$ALL_RST"
    done < <(rows_for_list "$failed")

    local tot_n=$(((tot_cap[1] > tot_cap[0] ? tot_cap[1] : tot_cap[0]) / 100))
    local tot_lbl="TOTAL (${tot_n})"
    if [ "${#tot_lbl}" -gt "$acct_nw" ]; then tot_lbl="TOTAL"; fi
    if [ "${#tot_lbl}" -gt "$acct_nw" ]; then tot_lbl="${tot_lbl:0:$((acct_nw - 1))}…"; fi
    local tot_ncell tot_extra="" tot_st="" tot_sc=""
    printf -v tot_ncell '%-*s %s' "$acct_g" "" "$tot_lbl"
    [ "$show_c5" -gt 0 ] && tot_extra+=" │ $(format_total_cell 2 "$col_quota_w" "$layout_tier")" || :
    [ "$show_cw" -gt 0 ] && tot_extra+=" │ $(format_total_cell 3 "$col_quota_w" "$layout_tier")" || :
    total_status_build "$status_pad"
    echo "$mid"
    printf '│ %-*s │ %s │ %s%s │ %s%-*s%s │%s\n' "$acct_w" "$tot_ncell" "$(format_total_cell 0 "$col_quota_w" "$layout_tier")" "$(format_total_cell 1 "$col_quota_w" "$layout_tier")" "$tot_extra" "$tot_sc" "$status_pad" "$tot_st" "$Z" "$ALL_RST"
    echo "$bot"
  else # layout_tier == 3: vertical blocks
    local col_w=11 block_idx=0 snap
    if [ "$tw" -ge 45 ] && [ "$max_nl" -gt 11 ]; then col_w="$max_nl"; fi
    print_vert_quota() { # $1 = label, $2 = val, $3 = reset epoch, $4 = optional no-reset flag
      local qlbl="$1" qval="$2" qepoch="${3:-0}" qpfx
      if [ "$tw" -gt 0 ] && [ "$tw" -lt 35 ]; then printf -v qpfx '%*s %s ' "$acct_g" "" "$qlbl"
      else printf -v qpfx '%*s %-*s  ' "$acct_g" "" "$col_w" "$qlbl"; fi
      local qpfx_len=${#qpfx}
      if [ "$tw" -gt 0 ] && [ "$qpfx_len" -ge "$tw" ]; then
        if [ "$tw" -lt 30 ]; then printf '%s\n' "${qpfx:0:$tw}"; else printf '%s\n' "${qpfx:0:$((tw - 1))}…"; fi
        return
      fi

      local cell_out=""
      if [ "$qval" = -1 ]; then cell_out=" off"
      elif quota_unavailable "$qval" "$qepoch" "${4:-}"; then cell_out="   -"
      elif [ "$qepoch" -eq 0 ]; then cell_out="$(pct "$qval")"
      elif [ "$tw" -le 0 ] || [ $((qpfx_len + 25)) -le "$tw" ]; then cell_out="$(printf '%s  %s' "$(pct "$qval")" "$(fmt_time "$qepoch")")"
      else
        local s_time; s_time="$(fmt_short_time "$qepoch")"
        if [ $((qpfx_len + 16)) -le "$tw" ]; then cell_out="$(printf '%s %s' "$(pct "$qval")" "$s_time")"
        else
          local avail_time=$((tw - qpfx_len - 5))
          if [ "$avail_time" -gt 1 ]; then cell_out="$(printf '%s %s' "$(pct "$qval")" "${s_time:0:$((avail_time - 1))}…")"
          else cell_out="$(pct "$qval")"; fi
        fi
      fi
      local full_line="${qpfx}${cell_out}"
      if [ "$tw" -gt 0 ] && [ "$tw" -lt 30 ] && [ "${#full_line}" -gt "$tw" ]; then printf '%s\n' "${full_line:0:$tw}"
      else printf '%s\n' "$full_line"; fi
    }

    print_vert_total_line() {
      local qlbl="$1" idx="$2" qpfx
      if [ "$tw" -gt 0 ] && [ "$tw" -lt 35 ]; then printf -v qpfx '%*s %s ' "$acct_g" "" "$qlbl"
      else printf -v qpfx '%*s %-*s  ' "$acct_g" "" "$col_w" "$qlbl"; fi
      local qpfx_len=${#qpfx}
      if [ "$tw" -gt 0 ] && [ "$qpfx_len" -ge "$tw" ]; then
        if [ "$tw" -lt 30 ]; then printf '%s\n' "${qpfx:0:$tw}"; else printf '%s\n' "${qpfx:0:$((tw - 1))}…"; fi
        return
      fi
      local cap="${tot_cap[$idx]}" rem="${tot_rem[$idx]}"
      if [ "$cap" -eq 0 ]; then
        printf '%s   -\n' "$qpfx"
        return
      fi
      local used_pct=$((((cap - rem) * 100 + cap / 2) / cap))
      local avg_rem=$((100 - used_pct))
      local c="$G"
      if [ "$avg_rem" -le 10 ]; then c="$R"; elif [ "$avg_rem" -le 40 ]; then c="$Y"; fi
      local pace_kind pace_full pace_short pace_dur pace_detail
      pool_pace_eval "$idx"
      if [ "$pace_kind" = spare ]; then pace_full="$pace_full at reset"
      elif [ "$pace_kind" = finish ]; then pace_full="runs $pace_full (<rst)"; fi
      local q_full="${rem}%/${cap}% (${used_pct}% used)"
      local q_mid="${rem}% (${used_pct}% used)"
      local q_min="${rem}% ${used_pct}%u"
      local cell_out=""
      if [ "$tw" -le 0 ] || [ $((qpfx_len + ${#q_full} + 2 + ${#pace_full})) -le "$tw" ]; then
        cell_out="${c}${q_full}${Z}  ${pace_full}"
      elif [ $((qpfx_len + ${#q_full} + 2 + ${#pace_short})) -le "$tw" ]; then
        cell_out="${c}${q_full}${Z}  ${pace_short}"
      elif [ $((qpfx_len + ${#q_full})) -le "$tw" ]; then
        cell_out="${c}${q_full}${Z}"
      elif [ $((qpfx_len + ${#q_mid})) -le "$tw" ]; then
        cell_out="${c}${q_mid}${Z}"
      elif [ $((qpfx_len + ${#q_min})) -le "$tw" ]; then
        cell_out="${c}${q_min}${Z}"
      else
        local avail=$((tw - qpfx_len))
        if [ "$tw" -lt 30 ]; then cell_out="${c}${q_min:0:$avail}${Z}"
        elif [ "$avail" -gt 1 ]; then cell_out="${c}${q_min:0:$((avail - 1))}…${Z}"
        else cell_out=""; fi
      fi
      printf '%s%s\n' "$qpfx" "$cell_out"
    }

    while read -r n; do
      [ "$block_idx" -gt 0 ] && echo ""
      block_idx=$((block_idx + 1))
      g5=""; g5r=0; gw=""; gwr=0; at=0
      if [ -n "${q_has["$n"]:-}" ]; then
        g5="${q_g5["$n"]:-}"
        g5r="${q_g5r["$n"]:-0}"
        gw="${q_gw["$n"]:-}"
        gwr="${q_gwr["$n"]:-0}"
        at="${q_at["$n"]:-0}"
      fi
      if [[ "$failed" == *" $n "* ]]; then g5=""; gw=""; fi
      if { [ -n "$g5" ] || [ -n "$gw" ]; } && { [ "$oldest" -eq 0 ] || [ "$at" -lt "$oldest" ]; }; then oldest=$at; fi
      acct_status "$n" "$g5" "$g5r" "$gw" "$gwr" "$failed" "$t"
      pool_accum_slot "$n" "$g5" "$g5r" "$gw" "$gwr"

      mk=""
      [ "$n" = "$cur" ] && mk="*"
      if is_locked "$n"; then mk+="!!"; any_locked=1; fi

      local pfx_str st_disp="$st"
      if [ "$tw" -gt 0 ] && [ "$tw" -lt 35 ]; then printf -v pfx_str '%-*s %s ' "$acct_g" "$mk" "$n"
      else printf -v pfx_str '%-*s %-*s  ' "$acct_g" "$mk" "$col_w" "$n"; fi
      if [ "$tw" -gt 0 ] && [ "${#pfx_str}" -ge "$tw" ]; then
        if [ "$tw" -lt 30 ]; then pfx_str="${pfx_str:0:$tw}"; else pfx_str="${pfx_str:0:$((tw - 1))}…"; fi
        st_disp=""
      elif [ "$tw" -gt 0 ]; then
        local avail_st=$((tw - ${#pfx_str}))
        if [ "${#st_disp}" -gt "$avail_st" ]; then
          if [ "$tw" -lt 30 ]; then st_disp="${st_disp:0:$avail_st}"
          elif [ "$avail_st" -gt 1 ]; then st_disp="${st_disp:0:$((avail_st - 1))}…"
          else st_disp=""; fi
        fi
      fi
      if [ -n "$st_disp" ]; then printf '%s%s%s%s\n' "$pfx_str" "$sc" "$st_disp" "$ALL_RST"
      else printf '%s\n' "$pfx_str"; fi

      print_vert_quota "GEMINI 5H" "$g5" "$g5r"
      print_vert_quota "GEMINI WEEK" "$gw" "$gwr"

      if [ "$show_c5" -gt 0 ] && [ -n "${q_c5["$n"]:-}" ]; then
        print_vert_quota "CLAUDE 5H" "${q_c5["$n"]}" "${q_c5r["$n"]:-0}" no-reset
      fi
      if [ "$show_cw" -gt 0 ] && [ -n "${q_cw["$n"]:-}" ]; then
        print_vert_quota "CLAUDE WEEK" "${q_cw["$n"]}" "${q_cwr["$n"]:-0}"
      fi
    done < <(rows_for_list "$failed")

    [ "$block_idx" -gt 0 ] && echo ""
    local tot_n=$(((tot_cap[1] > tot_cap[0] ? tot_cap[1] : tot_cap[0]) / 100))
    local tot_lbl="TOTAL (${tot_n})"
    local pfx_str tot_st="" tot_sc=""
    if [ "$tw" -gt 0 ] && [ "$tw" -lt 35 ]; then printf -v pfx_str '%-*s %s ' "$acct_g" "" "$tot_lbl"
    else printf -v pfx_str '%-*s %-*s  ' "$acct_g" "" "$col_w" "$tot_lbl"; fi
    if [ "$tw" -gt 0 ] && [ "${#pfx_str}" -ge "$tw" ]; then
      if [ "$tw" -lt 30 ]; then pfx_str="${pfx_str:0:$tw}"; else pfx_str="${pfx_str:0:$((tw - 1))}…"; fi
      tot_st=""
    else
      local avail_st=0
      [ "$tw" -gt 0 ] && avail_st=$((tw - ${#pfx_str}))
      total_status_build "$avail_st"
    fi
    if [ -n "$tot_st" ]; then printf '%s%s%s%s\n' "$pfx_str" "$tot_sc" "$tot_st" "$ALL_RST"
    else printf '%s\n' "$pfx_str"; fi

    print_vert_total_line "GEMINI 5H" 0
    print_vert_total_line "GEMINI WEEK" 1
    [ "$show_c5" -gt 0 ] && print_vert_total_line "CLAUDE 5H" 2 || :
    [ "$show_cw" -gt 0 ] && print_vert_total_line "CLAUDE WEEK" 3 || :
  fi

  print_pace_notes
  print_hidden_note "list" "$claude_hidden" 0 "$tw"
  print_tier_note "list" "$layout_tier" "$is_wide" "$tw"

  if [ -n "$LIVE" ] && [ -z "$cur" ]; then
    wrap_text "${Y}! The login in use matches no slot (just logged in to another account?). Run 'agyr save <name>' to store it; 'agyr use' will not overwrite any slot.${ALL_RST:-$Z}" "$tw"
  fi
  local legend="* = selected account"
  if [ "$any_locked" = 1 ]; then legend+=", !! = locked account, do not use this"; fi
  local msg
  if [ "$live" = 1 ]; then msg="Measured at $(fmt_time "$t")"
  elif [ "$oldest" -gt 0 ]; then msg="Oldest data measured at $(fmt_time "$oldest"). Run 'agyr list' (without -c) to refresh."
  else msg="No quota data yet; run 'agyr list' (without -c) to measure."; fi
  print_footer "$msg" "($legend)" "$tw"
}

# list [-c|--cached]: measure every account's real quota (agy usage --json, 0 tokens, in parallel) and print a table; * = selected account.
# -c only prints the saved data and does not call agy.
fmt_compact_reset() {
  local epoch="$1" b_epoch="${2:-}" pad="${3:-12}"
  if [ -z "$epoch" ] || [ "$epoch" = 0 ]; then
    echo "-"
    return
  fi
  local short_time; short_time="$(fmt_short_time "$epoch")"
  if [ -n "$b_epoch" ] && [ "$b_epoch" != 0 ]; then
    local diff=$((epoch - b_epoch))
    [ "$diff" -lt 0 ] && diff=$((-diff))
    if [ "$diff" -gt 120 ]; then
      local was_time
      if [[ "$b_epoch" =~ ^-?[0-9]+$ ]]; then
        was_time="$(LC_ALL=C printf '%(%H:%M)T' "$b_epoch" 2>/dev/null || date -d "@$b_epoch" '+%H:%M' 2>/dev/null || echo "")"
      else
        was_time="$(date -d "@$b_epoch" '+%H:%M' 2>/dev/null || echo "")"
      fi
      if [ -n "$was_time" ]; then
        local with_was="$short_time (was $was_time)"
        if [ "${#with_was}" -le "$pad" ]; then
          echo "$with_was"
          return
        fi
        local with_star="$short_time*"
        if [ "${#with_star}" -le "$pad" ]; then
          echo "$with_star"
          return
        fi
      fi
    fi
  fi
  if [ "${#short_time}" -gt "$pad" ]; then
    echo "${short_time:0:$((pad - 1))}…"
  else
    echo "$short_time"
  fi
}

fmt_full_reset() {
  local epoch="${1:-}" b_epoch="${2:-}" pad="${3:-35}"
  local rst="-"
  if [ -n "$epoch" ] && [ "$epoch" != 0 ]; then
    rst="$(fmt_time "$epoch")"
  fi
  if [ -n "$b_epoch" ] && [ "$b_epoch" != 0 ] && [ -n "$epoch" ] && [ "$epoch" != 0 ]; then
    local diff=$((epoch - b_epoch))
    if [ "$diff" -lt 0 ]; then diff=$((-diff)); fi
    if [ "$diff" -gt 120 ]; then
      local was_str
      if [[ "$b_epoch" =~ ^-?[0-9]+$ ]]; then
        was_str="$(LC_ALL=C printf '%(%I:%M %p)T' "$b_epoch" 2>/dev/null || date -d "@$b_epoch" '+%I:%M %p')"
      else
        was_str="$(date -d "@$b_epoch" '+%I:%M %p')"
      fi
      rst="$rst (was $was_str)"
    fi
  fi
  if [ "${#rst}" -gt "$pad" ]; then
    echo "${rst:0:$((pad - 1))}…"
  else
    echo "$rst"
  fi
}

