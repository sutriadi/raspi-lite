#!/bin/sh
setxkbmap us
[ -f ~/.Xresources ] && xrdb -merge ~/.Xresources
xsetroot -solid '#2e3440'
exec dbus-launch --exit-with-session icewm-session
