#!/bin/bash
# パターン2: Docker の中の mtb。ブラウザは起動できないので、表示された URL を Mac のブラウザで開き、
# 画面の接続コードをコンテナの端末に貼り付ける。抜けるときは exit（コンテナは消える）。
HERE=$(cd "$(dirname "$0")" && pwd)
docker image inspect mtb-connect-try > /dev/null 2>&1 || { echo "先に ./build.sh を実行してください"; exit 1; }
echo "Docker の中のシェルです（mtb はインストール済み）。終わったら exit。"
echo "  mtb profile add docker   →   管理画面の URL に http://localhost:8093/mt/admin"
exec docker run -it --rm --network mt-launcher --hostname docker-mtb mtb-connect-try
