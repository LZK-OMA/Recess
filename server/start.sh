#!/bin/bash
set +x
set -eu
cd -- "$(dirname -- "$0")"
if [[ -z "${DEEPSEEK_API_KEY:-}" ]]; then
    printf '请输入 DeepSeek API Key 并按回车，输入时不回显。\n' >&2
    IFS= read -rs DEEPSEEK_API_KEY </dev/tty
    printf '\n' >&2
fi
export DEEPSEEK_API_KEY
exec node ./index.mjs
