#!/bin/bash
set -eu
engine=/Applications/Nautilus.app/Contents/Resources/Runtime/NautilusEngine
uid=$(id -u)
user=$(id -un)
[[ "$uid" -gt 0 && "$user" =~ ^[a-zA-Z0-9._-]+$ ]] || exit 1
label=com.kaoskinkae.Nautilus.$uid
dest=/Library/LaunchDaemons/$label.plist
if [ "${1:-}" = remove ]; then
 cmd="/bin/launchctl bootout system/$label && /bin/rm '$dest'"
else
 if [ -e "$dest" ] && [ "${1:-}" != update ]; then exit 1;fi
 umask 077
 "$engine" --setup
 xml="<plist version=\"1.0\"><dict><key>Label</key><string>$label</string><key>UserName</key><string>$user</string><key>ProgramArguments</key><array><string>$engine</string><string>--service</string></array><key>RunAtLoad</key><true/><key>KeepAlive</key><true/><key>ThrottleInterval</key><integer>10</integer><key>ProcessType</key><string>Standard</string></dict></plist>"
 udp='<key>SockType</key><string>dgram</string><key>SockFamily</key><string>IPv4</string>'
 sockets="<key>AssociatedBundleIdentifiers</key><array><string>com.kaoskinkae.Nautilus</string></array><key>Sockets</key><dict><key>Discovery</key><dict>$udp<key>SockServiceName</key><string>1900</string><key>MulticastGroup</key><string>239.255.255.250</string></dict><key>Announcements</key><dict>$udp<key>SockServiceName</key><string>0</string></dict><key>Probe</key><dict>$udp<key>SockServiceName</key><string>0</string></dict></dict>"
 xml=$(printf '%s' "$xml" |sed "s|</dict></plist>|$sockets</dict></plist>|")
 printf '%s' "$xml" | plutil -lint -

 cmd="set -e; test ! -e '$dest'; set -C; umask 022; printf '%s' '$xml' > '$dest'; /usr/sbin/chown root:wheel '$dest'; /bin/chmod 644 '$dest'; /bin/launchctl bootstrap system '$dest' || { /bin/rm '$dest'; exit 1; }"
 if [ -e "$dest" ]; then
   backup="$dest.previous.$(date +%s)"
   cmd="set -e; test ! -e '$backup'; /bin/launchctl bootout system/$label; /bin/sleep 2; /bin/mv '$dest' '$backup'; set -C; umask 022; printf '%s' '$xml' > '$dest'; /usr/sbin/chown root:wheel '$dest'; /bin/chmod 644 '$dest'; /bin/launchctl bootstrap system '$dest' || { /bin/mv -f '$backup' '$dest'; /bin/launchctl bootstrap system '$dest'; exit 1; }"
 fi
fi
osascript - "$cmd" <<'OSA'
on run argv
 do shell script (item 1 of argv) with administrator privileges with prompt "Nautilus: configurar el servicio DLNA de este Mac"
end run
OSA
