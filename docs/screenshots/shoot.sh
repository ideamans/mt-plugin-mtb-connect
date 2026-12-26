#!/bin/bash
# MtbConnect と mtb のドキュメント用のスクリーンショットを撮り直す。
#
#   docs/screenshots/shoot.sh            → ../web/public/images/connect/*.webp
#
# 前提: mt-launcher のインスタンス mtb-connect（localhost:8093）が動いていること。隣の ../mtb をビルドして使う。
# 撮影用の架空のユーザー hanako（山田 花子）を作り、そのユーザーで許可する（パスワードは毎回作り直し、どこにも残さない）。
# プラグインの設定は撮影の前に既定（全員に許可・Data API の URL 空・戻り先は既定値の mtb studio）へ戻し、終わっても戻したままにする。
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
HARNESS=$(cd "$ROOT/.." && pwd)
DEST=${DEST:-$HARNESS/web/public/images/connect}
CONTAINER=${CONTAINER:-mt-launcher-mtb-connect}
ADMIN=http://localhost:8093/mt/admin
export OUT=$HERE/out ADMIN_PW=$HARNESS/mt-launcher/.secrets/mtb-connect/admin-password
PY=${PY:-python3}
$PY -c 'import pyte' 2>/dev/null || { echo "pyte が要ります（python3 -m venv で入れて PY= で渡す）" >&2; exit 2; }
[ -d "$HERE/node_modules/playwright" ] || (cd "$HERE" && bun install)

rm -rf "$OUT" && mkdir -p "$OUT" "$DEST"
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
export USER_PW=$WORK/hanako.pw
python3 -c "import secrets;print(secrets.token_urlsafe(16),end='')" > "$USER_PW"; chmod 600 "$USER_PW"
docker cp "$HERE/demo-user.pl" "$CONTAINER:/tmp/demo-user.pl" >/dev/null
docker exec -i -w /mt "$CONTAINER" perl -I/mt/lib -I/mt/extlib /tmp/demo-user.pl < "$USER_PW" >/dev/null
cfg() { docker exec "$CONTAINER" perl -I/mt/lib -I/mt/extlib -e 'chdir "/mt"; use MT; MT->new; MT->component("MtbConnect")->set_config_value($ARGV[0],$ARGV[1],"system")' "$1" "$2"; }
cfgdel() { docker exec "$CONTAINER" perl -I/mt/lib -I/mt/extlib -e 'chdir "/mt"; use MT; MT->new; my $d=MT->component("MtbConnect")->get_config_obj("system"); my $h=$d->data||{}; delete $h->{$ARGV[0]}; $d->data($h); $d->save' "$1"; }
cfg all_users 1; cfg data_api_url ''; cfgdel allowed_callbacks

(cd "$HARNESS/mtb" && go build -o "$WORK/mtb" ./cmd/mtb)
export MTB_LANG=ja MTB_LOG=off MTB_AUDIT_LOG=off TERM=xterm-256color COLORTERM=truecolor
term() { # $1=名前 $2=窓の題 $3=表示するコマンド $4=台本 $5...=引数
  local name=$1 title=$2 show=$3 script=$4; shift 4
  echo "$script" > "$WORK/$name.json"
  SHOW_CMD="$show" $PY "$HERE/term.py" "$OUT/$name.html" "$title" "$WORK/$name.json" -- "$@"
  (cd "$HERE" && node browser.mjs html "$OUT/$name.html" "$name")
}

# 1. プロファイルの登録（MtbConnect あり・ブラウザ方式）。偽の open が許可画面を撮って [許可する] を押す
export MTB_CONFIG_DIR=$WORK/cfg1
SHOT_NAME=browser PATH="$HERE/bin:$PATH" term profile-add "mtb profile add" "mtb profile add" \
  '[["プロファイル名","prod\r"],["管理画面の URL","'$ADMIN'\r"],["mtb Connect","\r"]]' "$WORK/mtb" profile add
for _ in $(seq 1 50); do [ -f "$OUT/browser-done.png" ] && break; sleep 0.3; done

# 2. SSH の先など（リモート方式）。許可画面を撮って [許可する] → 画面の接続コードを貼り付ける
export MTB_CONFIG_DIR=$WORK/cfg2
"$WORK/mtb" profile add prod --admin-url "$ADMIN" < /dev/null > /dev/null 2>&1
(
  while ! grep -qo "$ADMIN?[A-Za-z0-9_%&=.+~-]*" "$WORK/remote.url" 2>/dev/null; do sleep 0.3; done
  cd "$HERE" && node browser.mjs approve "$(grep -o "$ADMIN?[A-Za-z0-9_%&=.+~-]*" "$WORK/remote.url" | head -1)" remote
) &
TERM_LOG=$WORK/remote.url term auth-remote "mtb auth login --no-browser（SSH の先）" "mtb auth login --no-browser" \
  '[["接続コード","@file:'$OUT'/remote.code"]]' "$WORK/mtb" auth login --no-browser
wait

# 3. 管理画面
(cd "$HERE" && node browser.mjs plugins plugins && node browser.mjs settings settings)
# 連携できるユーザーを絞った設定画面（撮ったら既定に戻す）
docker cp "$HERE/restrict-users.pl" "$CONTAINER:/tmp/restrict-users.pl" >/dev/null
docker exec -w /mt "$CONTAINER" perl -I/mt/lib -I/mt/extlib /tmp/restrict-users.pl
(cd "$HERE" && node browser.mjs settings settings-users)
docker exec -w /mt "$CONTAINER" perl -I/mt/lib -I/mt/extlib /tmp/restrict-users.pl off

for f in "$OUT"/*.png; do
  cwebp -quiet -q 88 "$f" -o "$DEST/$(basename "${f%.png}").webp"
done
ls -1 "$DEST"
