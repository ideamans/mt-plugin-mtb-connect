#!/bin/sh
# localhost:8093 → MT のコンテナ（mt-launcher のネットワークの mt-launcher-mtb-connect:80）
socat TCP-LISTEN:8093,fork,reuseaddr,bind=127.0.0.1 TCP:${MT_HOST:-mt-launcher-mtb-connect}:80 &
exec "$@"
