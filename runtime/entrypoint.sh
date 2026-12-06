#!/bin/bash
# Start Family mruby headless for the app tools (tools/fmrb_dev).
#
#   /run/fm  run directory (control and inject sockets), bind-mounted
#   /data    user directory (/home, /etc, /app/usr), bind-mounted
#
# The first start's /etc is the distribution's with the debug server on
# (app start / list / stop), the keyboard layout and language from the
# environment, and the boot splash off. An /etc kept from an earlier start
# is the user's and is left alone, except that the debug server is turned
# on again: the tools cannot work without it.
set -e

dist=/usr/share/family-mruby/root
seed=/tmp/fmrb-etc-seed
rm -rf "$seed"
cp -r "$dist/etc" "$seed"
conf="$seed/system_conf.toml"
sed -i -E \
  -e 's/^debugd *=.*/debugd = true/' \
  -e "s/^keyboard_layout *=.*/keyboard_layout = \"${FMRB_KEYBOARD:-us}\"/" \
  -e "s/^language *=.*/language = \"${FMRB_LANGUAGE:-en}\"/" \
  -e 's/^boot_splash *=.*/boot_splash = false/' \
  "$conf"

user_conf=/data/etc/system_conf.toml
if [ -f "$user_conf" ]; then
  sed -i -E 's/^debugd *=.*/debugd = true/' "$user_conf"
fi

# The package's debug server listens on 127.0.0.1:5565 inside the
# container; docker publishes 5566 (to 127.0.0.1 on the PC only).
socat TCP-LISTEN:5566,fork,reuseaddr TCP:127.0.0.1:5565 &

export HOME=/tmp
export SDL_VIDEODRIVER=dummy
export SDL_AUDIODRIVER=dummy
exec family-mruby --machine sdl --run-dir /run/fm --user-dir /data \
  --cache-dir /tmp/fmrb-cache --etc-seed "$seed" "$@"
