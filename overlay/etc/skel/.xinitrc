#!/bin/sh
setxkbmap us
[ -f ~/.Xresources ] && xrdb -merge ~/.Xresources
xsetroot -solid '#8c1842'
# Ruztpi Desktop; IceWM takes over if it ever fails, so the computer stays usable.
exec dbus-launch --exit-with-session sh -c 'rdesk --wm || exec icewm-session'
