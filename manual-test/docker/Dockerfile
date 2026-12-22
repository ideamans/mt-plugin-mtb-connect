# Docker の中の mtb（ブラウザを起動できない環境）。localhost:8093 を MT のコンテナへ中継するので、
# 表示される URL は Mac のブラウザでもそのまま開ける。
FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates socat && rm -rf /var/lib/apt/lists/*
COPY mtb /usr/local/bin/mtb
COPY entrypoint.sh /entrypoint.sh
ENV MTB_LANG=ja
ENTRYPOINT ["/entrypoint.sh"]
CMD ["bash"]
