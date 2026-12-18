export PAGER=less EDITOR=hx
# Start the desktop automatically on tty1
if [ -z "$DISPLAY" ] && [ "$(tty)" = /dev/tty1 ]; then
    exec startx -- -nolisten tcp vt1 >/tmp/xorg-$USER.log 2>&1
fi
