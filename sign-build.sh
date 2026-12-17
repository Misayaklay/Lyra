#!/bin/bash
# Sign only the Lyra bundle produced by build.sh.
set -euo pipefail
cd "$(dirname "$0")"
app=dist/Lyra.app
if [[ "${LYRA_PUBLIC_BUILD:-0}" == 1 ]]; then app=.build/public/Lyra.app; fi
id=local.fuci.lyrics
config="$HOME/Library/Application Support/Lyra/Signing"
[[ $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == "$id" ]]
if [[ "${LYRA_PUBLIC_BUILD:-0}" == 1 ]]; then
    fingerprint=2C6C32BDDB06C7F25659D4D599CB29D37E6705BD
    codesign --force --timestamp=none --sign "$fingerprint" "$app"
    codesign --verify --strict --all-architectures -R="identifier \"$id\" and certificate leaf = H\"$fingerprint\"" "$app"
elif [[ -d "$config" ]]; then
    fingerprint=$(cat "$config/identity")
    [[ "$fingerprint" =~ ^[A-Fa-f0-9]{40}$ ]] || { echo "本机签名标识无效，已停止构建。" >&2; exit 1; }
    codesign --force --timestamp=none --sign "$fingerprint" "$app"
    codesign --verify --strict --all-architectures -R="identifier \"$id\" and certificate leaf = H\"$fingerprint\"" "$app"
else
    if [[ -d /Applications/Lyra.app ]] && codesign -d -r- /Applications/Lyra.app 2>&1 | grep 'designated =>.*certificate' >/dev/null; then
        echo "已安装的 Lyra 使用证书签名，缺少本机配置，停止以避免覆盖。" >&2
        exit 1
    fi
    echo "未配置本机签名，使用临时签名。可运行 ./setup-local-signing.sh 配置。" >&2
    codesign --force --sign - "$app"
fi
codesign --verify --strict --all-architectures "$app"
