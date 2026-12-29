# auto5h: manage the event-driven 5-hour quota renewal hook (systemd --user, Linux).
cmd_auto5h() {
  local action="${1:-on}"
  [ $# -eq 0 ] || shift
  if [ "$ON_WINDOWS" = 1 ]; then
    die "auto5h requires Linux systemd --user; on Windows run 'agyr test' or use Task Scheduler" 1
  fi
  command -v python3 >/dev/null 2>&1 || die "python3 is required for 'agyr auto5h'" 1
  local hook="$SELF_DIR/../auto5h/acct-reset-hook"
  [ -f "$hook" ] || die "auto5h hook not found: $hook" 1

  local bin_path
  bin_path="$(command -v agyr 2>/dev/null || echo "$SELF_DIR/agyr")"
  case "$action" in
    on|enable)
      [ $# -eq 0 ] || die "usage: agyr auto5h [on|off|status|run|schedule|uninstall]" 2
      exec python3 "$hook" install --tool agyr --bin "$bin_path"
      ;;
    off|disable)
      [ $# -eq 0 ] || die "usage: agyr auto5h off" 2
      exec python3 "$hook" disable
      ;;
    uninstall)
      [ $# -eq 0 ] || die "usage: agyr auto5h uninstall" 2
      exec python3 "$hook" uninstall
      ;;
    status)
      [ $# -eq 0 ] || die "usage: agyr auto5h status" 2
      exec python3 "$hook" status
      ;;
    run)
      exec python3 "$hook" run "$@"
      ;;
    schedule)
      exec python3 "$hook" schedule "$@"
      ;;
    *)
      die "usage: agyr auto5h [on|off|status|run|schedule|uninstall]" 2
      ;;
  esac
}
