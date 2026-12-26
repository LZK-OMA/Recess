#!/bin/bash
set +x
set -eu
cd -- "$(dirname -- "$0")"

provider=tongji
case "${1:-}" in
    tongji|deepseek) provider=$1; shift ;;
esac
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --check && "$1" != --probe ) ]]; then
    printf '用法 bash server/start.sh [tongji|deepseek] [--check|--probe]\n' >&2
    exit 1
fi

if [[ "$provider" == tongji ]]; then
    unset DEEPSEEK_API_KEY
    key_name=TONGJI_API_KEY
    printf '目标为同济大学 agi.tongji.edu.cn，仅接受同济平台 Key。\n' >&2
else
    unset TONGJI_API_KEY
    key_name=DEEPSEEK_API_KEY
    printf '目标为 DeepSeek 官方 api.deepseek.com，请勿输入同济平台 Key。\n' >&2
fi
if [[ -z "${!key_name:-}" ]]; then
    printf '请输入 %s 并按回车，输入时不回显。\n' "$key_name" >&2
    IFS= read -rs "$key_name" </dev/tty
    printf '\n' >&2
fi
export "$key_name"
exec node ./index.mjs "$provider" "$@"
