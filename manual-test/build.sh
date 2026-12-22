#!/bin/bash
# 手で試すための mtb を作る。隣の ../../mtb（作業中のソース）から、この Mac 用と Docker 用（linux）の2つ。
# Docker のイメージ mtb-connect-try も作る。
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
MTB=$(cd "$HERE/../../mtb" && pwd)
ARCH=$(docker version --format '{{.Server.Arch}}')
mkdir -p "$HERE/bin"
(cd "$MTB" && go build -o "$HERE/bin/mtb" ./cmd/mtb)
(cd "$MTB" && GOOS=linux GOARCH="$ARCH" CGO_ENABLED=0 go build -o "$HERE/docker/mtb" ./cmd/mtb)
docker build -q -t mtb-connect-try "$HERE/docker" > /dev/null
echo "作成しました: bin/mtb（この Mac 用）・イメージ mtb-connect-try（linux/${ARCH}）"
"$HERE/bin/mtb" --version
