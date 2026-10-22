#!/usr/bin/env bash
# 根目录快捷入口 → deploy/
exec "$(dirname "$0")/deploy/start-web.sh" "$@"
