#!/usr/bin/env bash
# Tarball install.sh over a running older copy: the new version must end up
# running with no uninstall. Uses the released 0.43.1 tarball as the old one.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist/old
[ -f dist/old/claudenotch-0.43.1-linux.tar.gz ] || gh release download v0.43.1 -R rawsun007/claude-notch -p '*.tar.gz' -D dist/old --clobber
docker run --rm -v "$PWD:/src:ro" claudenotch-linux-test bash -c '
  set -u
  export HOME=/home/tester DISPLAY=:5
  cd ~ && cp -r /src /tmp/b && (cd /tmp/b && rm -f dist/*.tar.gz && packaging/build-tarball.sh >/dev/null)
  Xvfb :5 >/dev/null 2>&1 & sleep 1
  tar xzf /src/dist/old/claudenotch-0.43.1-linux.tar.gz && ./claudenotch-0.43.1-linux/install.sh >/dev/null 2>&1
  sleep 3; echo "before: $(curl -s http://127.0.0.1:53127/ping)"
  # The version comes from the tarball just built, not a literal: this test
  # broke the day the shared core moved from 0.44 to 0.45.
  NEW=$(ls /tmp/b/dist/*.tar.gz); V=$(basename "$NEW" | sed -E "s/^claudenotch-(.*)-linux\.tar\.gz$/\1/")
  tar xzf "$NEW" && ./claudenotch-$V-linux/install.sh
  for _ in $(seq 40); do curl -s http://127.0.0.1:53127/ping | grep -qF "\"$V\"" && break; sleep 0.5; done
  echo "after:  $(curl -s http://127.0.0.1:53127/ping)"
  n=$(pgrep -fc "python3[.0-9]* .*claudenotch( |$)")
  curl -s http://127.0.0.1:53127/ping | grep -qF "\"$V\"" && [ "$n" = "1" ] && echo "PASS  install.sh over a running 0.43.1 leaves one $V copy running" || echo "FAIL  $n copies, ping: $(curl -s http://127.0.0.1:53127/ping)"
'
