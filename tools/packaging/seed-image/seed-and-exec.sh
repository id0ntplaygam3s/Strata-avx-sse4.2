#!/bin/sh
# Seed the components volume with the custom Pascal/AVX-floor engine
# packages when it is empty, then hand over to the stock entrypoint.
#
# The stock image ships ready-made engine packages at /opt/strata/components.
# This image keeps the custom ones at /opt/strata-seed (a path NO mount
# shadows) and copies them in on first start, when the components mount is
# still empty. Keep the components mount a BIND MOUNT that starts empty:
# a named volume would arrive pre-filled with the stock packages and the
# seed would never run.
set -e
DEST=/opt/strata/components
mkdir -p "$DEST"
if [ -z "$(ls -A "$DEST" 2>/dev/null)" ]; then
  echo "[seed] $DEST empty - seeding custom engine + q4_lite shape packages (sm_61 / AVX floor)"
  cp -a /opt/strata-seed/. "$DEST"/
else
  echo "[seed] $DEST already populated - leaving as is"
fi
exec /usr/bin/tini -- /opt/strata/entrypoint.sh "$@"
