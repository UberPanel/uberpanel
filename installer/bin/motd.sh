# UberPanel login banner (installed to /etc/profile.d). Shown to root only.
if [ "$(id -u)" = 0 ] && [ -n "$PS1" ] && [ -r /etc/olspanel/port ]; then
  _ip="$(cat /usr/local/olspanel/mypanel/etc/ip 2>/dev/null || hostname -I | awk '{print $1}')"
  _ver="$(cat /usr/local/olspanel/mypanel/VERSION 2>/dev/null)"
  printf '\n  \033[1mUberPanel %s\033[0m   https://%s:%s\n' "$_ver" "$_ip" "$(cat /etc/olspanel/port)"
  printf '  Load: %s   RAM: %s   Disk /: %s\n' "$(cut -d' ' -f1-3 /proc/loadavg)" \
    "$(free -m | awk '/^Mem:/{printf "%d/%d MB", $3, $2}')" "$(df -h / | awk 'NR==2{print $3"/"$2" ("$5")"}')"
  printf '  Commands: uberpanel --help\n\n'
  unset _ip _ver
fi
