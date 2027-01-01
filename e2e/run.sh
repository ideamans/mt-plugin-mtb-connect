#!/bin/bash
# MtbConnect の通し試験。mt-launcher のインスタンス mtb-connect（MT 9.3.1・localhost:8093）と、隣の ../mtb を使う。
# ブラウザの代わりに curl で管理画面を操作する（ブラウザ方式は偽の open が [許可する] を押して 127.0.0.1 へ戻る）。
# パスワードは .secrets から直接渡し、表示しない。
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
HARNESS=$(cd "$ROOT/.." && pwd)
W=$ROOT/e2e/work
PORT=${PORT:-8093}
B=http://localhost:$PORT/mt/admin
T="$B?__mode=mtb_connect_token"
CONTAINER=${CONTAINER:-mt-launcher-mtb-connect}
SECRET=$HARNESS/mt-launcher/.secrets/mtb-connect/admin-password
rm -rf "$W" && mkdir -p "$W/bin" && cd "$W" || exit 2
export MTB_CONFIG_DIR=$W/mtbcfg MTB_LOG=off MTB_AUDIT_LOG=off MTB_LANG=ja
(cd "$HARNESS/mtb" && go build -o "$W/mtb" ./cmd/mtb) || exit 2
pass=0 fail=0
ok() { echo "  ok   $*"; pass=$((pass + 1)); }
ng() { echo "  NG   $*"; fail=$((fail + 1)); }
check() { if eval "$2"; then ok "$1"; else ng "$1"; fi; }
qv() { python3 -c "import urllib.parse,sys;print(urllib.parse.parse_qs(urllib.parse.urlparse(sys.argv[1]).query).get(sys.argv[2],[''])[0])" "$1" "$2"; }
magic() { grep -o 'name="magic_token" value="[0-9a-zA-Z]*' "$1" | head -1 | sed 's/.*value="//'; }
cfg() { docker exec "$CONTAINER" perl -I/mt/lib -I/mt/extlib -e 'chdir "/mt"; use MT; MT->new; my $p=MT->component("MtbConnect"); $p->set_config_value($ARGV[0],$ARGV[1],"system")' "$1" "$2"; }
# 設定を消して既定値に戻す（一度も保存していない状態と同じ）
cfgdel() { docker exec "$CONTAINER" perl -I/mt/lib -I/mt/extlib -e 'chdir "/mt"; use MT; MT->new; my $p=MT->component("MtbConnect"); my $d=$p->get_config_obj("system"); my $h=$d->data||{}; delete $h->{$ARGV[0]}; $d->data($h); $d->save' "$1"; }
getcb() { docker exec "$CONTAINER" perl -I/mt/lib -I/mt/extlib -e 'chdir "/mt"; use MT; MT->new; my $c=MT->component("MtbConnect")->get_config_hash("system"); print $c->{allowed_callbacks}//""'; }
# サインイン（ログイン画面が引き継いだ値を、そのまま送り直す）。$1=jar $2=ユーザー $3=パスワードのファイル $4=許可の URL
signin() {
  local args=() k
  for k in client callback state code_challenge code_challenge_method; do args+=(--data-urlencode "$k=$(qv "$4" $k)"); done
  curl -s -c "$1" -b "$1" "$4" -o /dev/null
  printf %s "$(cat "$3")" | curl -s -c "$1" -b "$1" -H 'Sec-Fetch-Site: same-origin' --data-urlencode "__mode=mtb_connect_authorize" "${args[@]}" \
    --data-urlencode "username=$2" --data-urlencode "password@-" "$B"
}
# 許可画面で [許可する] / [キャンセル] を押す。$1=jar $2=許可の URL $3=approve|cancel。応答（本文）を出す
press() {
  local args=() k
  for k in client callback state code_challenge code_challenge_method; do args+=(--data-urlencode "$k=$(qv "$2" $k)"); done
  curl -s -c "$1" -b "$1" "$2" -o page.html
  curl -s -c "$1" -b "$1" -H 'Sec-Fetch-Site: same-origin' --data-urlencode "__mode=mtb_connect_authorize" "${args[@]}" \
    --data-urlencode "magic_token=$(magic page.html)" --data-urlencode "$3=1" "$B" "${@:4}"
}
code_in() { grep -o 'value="mtbc-[A-Za-z0-9_-]*' | head -1 | sed 's/value="//'; }
pkce() { V=$(python3 -c "import secrets;print(secrets.token_urlsafe(32))"); CH=$(python3 -c "import hashlib,base64,sys;print(base64.urlsafe_b64encode(hashlib.sha256(sys.argv[1].encode()).digest()).rstrip(b'=').decode())" "$V"); }
tok() { curl -s -o /dev/null -w '%{http_code}' -d "$1" "$T"; }
authurl() { echo "$B?__mode=mtb_connect_authorize&client=${2:-e2e}&code_challenge=$1&code_challenge_method=S256"; }

cfg all_users 1
echo "== プラグイン"
check "管理画面の mtb_connect_info が答える" "curl -s '$B?__mode=mtb_connect_info' | grep -q '\"plugin\":\"MtbConnect\"'"
check "Data API の /mtb-connect は無い（口は管理画面だけ）" "curl -s http://localhost:$PORT/mt/mt-data-api.cgi/v7/mtb-connect | grep -q '\"code\":404'"

echo "== リモート方式（端末なし・2段）"
./mtb profile add mc --admin-url "$B" < /dev/null > /dev/null 2>&1
./mtb auth login --profile mc < /dev/null > step1.out 2>&1; rc=$?
check "端末なしは URL を出して終了コード 2" "[ $rc = 2 ]"
URL=$(grep -o "$B?[^ ]*" step1.out)
check "callback を付けない" "! echo '$URL' | grep -q callback="
signin jar admin "$SECRET" "$URL" > consent.html
check "サインインのあとは許可画面が出る" "grep -q 'name=\"approve\"' consent.html"
VC=$(grep -o '確認コード: [A-Z]\{4\}-[A-Z]\{4\}' step1.out | sed 's/.*: //')
check "mtb と許可画面に同じ確認コードが出る" "[ -n '$VC' ] && grep -q '>$VC<' consent.html"
check "サインインしただけではコードが出ない" "! grep -q 'value=\"mtbc-' consent.html"
args=(); for k in client code_challenge code_challenge_method; do args+=(--data-urlencode "$k=$(qv "$URL" $k)"); done
curl -s -c jar -b jar -H 'Sec-Fetch-Site: same-origin' --data-urlencode "__mode=mtb_connect_authorize" "${args[@]}" --data-urlencode "approve=1" "$B" > nomagic.html
check "magic_token の無い [許可する] は通らない" "! grep -q 'value=\"mtbc-' nomagic.html"
CODE=$(press jar "$URL" approve | code_in)
check "[許可する] で接続コードが出る" "[ -n '$CODE' ]"
check "--code で引き換えられる" "./mtb auth login --profile mc --code '$CODE' < /dev/null > /dev/null 2>&1"
check "同じコードの2回目は止まる" "! ./mtb auth login --profile mc --code '$CODE' < /dev/null > /dev/null 2>&1"
check "サインインした状態で API が通る" "./mtb sites list --fields id > /dev/null 2>&1"
check "取り直せる" "./mtb auth refresh --profile mc > /dev/null 2>&1"

echo "== ブラウザ方式（偽の open が [許可する] を押して 127.0.0.1 へ戻る）"
cat > bin/open <<OPEN
#!/bin/bash
( sleep 1; LOC=\$(cd "$W" && source "$W/lib.sh" && press jar "\$1" "\${ACTION:-approve}" -o /dev/null -w '%{redirect_url}'); curl -s "\$LOC" -o /dev/null ) >/dev/null 2>&1 &
OPEN
chmod +x bin/open
{ declare -f qv magic press; echo "B=$B"; } > lib.sh
check "許可するとサインインが済む" "PATH=$W/bin:\$PATH ./mtb auth login --profile mc --browser < /dev/null > /dev/null 2>&1"
out=$(ACTION=cancel PATH=$W/bin:$PATH ./mtb auth login --profile mc --browser < /dev/null 2>&1)
check "キャンセルすると中止する" "echo \"\$out\" | grep -q キャンセル"

echo "== Web サービスの戻り先（mtb studio など）"
CB=https://studio.example.com/connect/callback
ST=st-$(python3 -c "import secrets;print(secrets.token_urlsafe(18))")
./mtb auth login --profile mc --callback-url "$CB" --state "$ST" < /dev/null > cb.json 2> cb.err; rc=$?
check "設定に無い戻り先でも mtb は URL と確認コードを JSON で出す（終了コード 0）" "[ $rc = 0 ] && grep -q confirmationCode cb.json"
CBURL=$(python3 -c "import json;print(json.load(open('cb.json'))['authorizeUrl'])")
curl -s -b jar "$CBURL" -o cbpage.html
check "許可されていない戻り先の許可画面はエラー" "grep -q 'リンクが正しくありません（callback）' cbpage.html && ! grep -q 'name=\"approve\"' cbpage.html"
cfg allowed_callbacks "https://other.example.com/cb
$CB"
curl -s -b jar "$CBURL" -o cbpage.html
check "許可した戻り先なら許可画面に送り先のホストを出す" "grep -q '<strong>studio.example.com</strong>' cbpage.html && grep -q 'name=\"approve\"' cbpage.html"
loc=$(press jar "$CBURL" approve -o /dev/null -w '%{redirect_url}')
check "許可すると戻り先へ code と state を付けて戻す" "echo '$loc' | grep -q '^$CB?code=mtbc-.*state=$ST'"
CBC=$(qv "$loc" code)
./mtb auth login --profile mc --code "$CBC" > cbcode.out 2>&1
check "戻り先が受け取ったコードで --code を実行するとサインインできる" "./mtb users get me --fields name 2>/dev/null | grep -q admin"
pkce; for bad in 'https://studio.example.com/connect/callback/' 'https://studio.example.com/connect/callbackx' 'http://studio.example.com/connect/callback' 'https://STUDIO.example.com/connect/callback'; do
  curl -s -b jar "$(authurl "$CH")&callback=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1],safe=''))" "$bad")&state=$ST" -o bad.html
  check "完全一致でない戻り先は拒否: $bad" "grep -q 'リンクが正しくありません（callback）' bad.html"
done
check "mtb は ? を含む戻り先を受け付けない" "! ./mtb auth login --profile mc --callback-url '$CB?x=1' --state '$ST' > /dev/null 2>&1"
check "mtb は短い state を受け付けない" "! ./mtb auth login --profile mc --callback-url '$CB' --state short > /dev/null 2>&1"
cfgdel allowed_callbacks

echo "== 許可する戻り先の既定値は mtb studio（studio.mtbcli.com）"
SCB=https://studio.mtbcli.com/connect/callback
enc() { python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1],safe=''))" "$1"; }
pkce; SURL="$(authurl "$CH")&callback=$(enc "$SCB")&state=$ST"
curl -s -b jar "$SURL" -o studio.html
check "既定値のままなら studio の戻り先で許可画面を出し、送り先のホストを示す" "grep -q '<strong>studio.mtbcli.com</strong>' studio.html && grep -q 'name=\"approve\"' studio.html"
loc=$(press jar "$SURL" approve -o /dev/null -w '%{redirect_url}')
check "許可すると studio の戻り先へ code と state を付けて戻す" "echo '$loc' | grep -q '^$SCB?code=mtbc-.*state=$ST'"
for bad in 'https://studio.mtbcli.com/connect/callback/' 'https://studio.mtbcli.com/other' 'http://studio.mtbcli.com/connect/callback' 'https://studio.mtbcli.com.evil.example/connect/callback'; do
  curl -s -b jar "$(authurl "$CH")&callback=$(enc "$bad")&state=$ST" -o bad.html
  check "studio でも完全一致でなければ拒否: $bad" "grep -q 'リンクが正しくありません（callback）' bad.html"
done
cfg allowed_callbacks ''
curl -s -b jar "$SURL" -o studio.html
check "許可する戻り先を空にすると studio の戻り先も拒否" "grep -q 'リンクが正しくありません（callback）' studio.html"
cfgdel allowed_callbacks
curl -s -b jar "$B?__mode=cfg_plugins&blog_id=0" -o cfgp.html
check "設定画面の許可する戻り先に、既定値の studio の URL が入っている" "grep -q 'name=\"allowed_callbacks\"[^>]*>$SCB<' cfgp.html"
check "設定画面の説明に既定値の studio の URL を出す（%s のまま出さない）" "grep -q 'mtb studio（${SCB}）' cfgp.html && ! grep -q '（%s）' cfgp.html"

echo "== 引き換えの守り"
pkce; C=$(press jar "$(authurl "$CH")" approve | code_in)
check "違う検証値は 401" "[ \$(tok 'clientId=mtb&code=$C&codeVerifier=$(python3 -c 'import secrets;print(secrets.token_urlsafe(32))')') = 401 ]"
check "違う検証値で試したコードは消えている" "[ \$(tok 'clientId=mtb&code=$C&codeVerifier=$V') = 401 ]"
pkce; C=$(press jar "$(authurl "$CH")" approve | code_in)
check "clientId なしは 400" "[ \$(tok 'code=$C&codeVerifier=$V') = 400 ]"
cfg data_api_url https://api.example.com/cgi-bin/mt/mt-data-api.cgi
pkce; C=$(press jar "$(authurl "$CH")" approve | code_in)
check "設定した Data API の URL が引き換えの応答で返る" "curl -s -d 'clientId=mtb&code=$C&codeVerifier=$V' '$T' | grep -q 'api.example.com/cgi-bin/mt/mt-data-api.cgi'"
cfg data_api_url ''
pkce; C=$(press jar "$(authurl "$CH")" approve | code_in)
check "設定が無ければ、Host ヘッダのホストを Data API の URL に使わない" "! curl -s -H 'Host: evil.example' -d 'clientId=mtb&code=$C&codeVerifier=$V' '$T' | grep -q 'evil.example'"
pkce; curl -s -c jar -b jar "$B?__mode=mtb_connect_authorize&code_challenge=$CH&code_challenge_method=S256&client=%E5%85%AC%E5%BC%8F%E3%83%84%E3%83%BC%E3%83%AB(%E6%89%BF%E8%AA%8D%E6%B8%88%E3%81%BF)%20host-1" -o cl.html
check "名乗る名前から説明文に使える文字を落とす" "grep -q '>() host-1<' cl.html"
check "GET では引き換えない" "[ \$(curl -s -o /dev/null -w '%{http_code}' '$T&code=x') = 405 ]"
for cb in 'http://evil.example.com/cb' 'https://127.0.0.1:5000/cb' 'http://127.0.0.1:5000/cb?x=1' 'http://127.0.0.1.evil.com:5000/cb' 'http://localhost:5000/cb'; do
  curl -s -c jar -b jar -G --data-urlencode "__mode=mtb_connect_authorize" --data-urlencode "client=t" --data-urlencode "code_challenge=$CH" \
    --data-urlencode "code_challenge_method=S256" --data-urlencode "callback=$cb" --data-urlencode "state=abc" "$B" -o cb.html
  check "戻り先 $cb は断る" "grep -q 'リンクが正しくありません（callback）' cb.html"
done
curl -s -c jar -b jar "$B?__mode=mtb_connect_authorize&client=t&code_challenge=$CH&code_challenge_method=plain" -o cb.html
check "code_challenge_method=plain は断る" "grep -q 'code_challenge_method' cb.html"

echo "== ユーザー"
U=e2e$RANDOM; python3 -c "import secrets;print(secrets.token_urlsafe(16),end='')" > user.pw; chmod 600 user.pw
python3 -c "import json;print(json.dumps({'name':'$U','displayName':'E2E','email':'$U@example.com','password':open('user.pw').read(),'systemPermissions':['sign_in_cms']}))" > user.json
UID_=$(./mtb users create --user @user.json --fields id --extract id 2>/dev/null); rm -f user.json
pkce; signin jar2 "$U" user.pw "$(authurl "$CH")" > u.html
check "sign_in_data_api の無いユーザーは許可画面を出さない" "grep -q 'Data API へのサインインが許可されていません' u.html"
./mtb users update "$UID_" --user '{"systemPermissions":["sign_in_cms","sign_in_data_api"]}' --fields id > /dev/null 2>&1
signin jar2 "$U" user.pw "$(authurl "$CH")" > u.html
check "sign_in_data_api があれば許可画面" "grep -q 'name=\"approve\"' u.html"
C=$(press jar2 "$(authurl "$CH")" approve | code_in)
cfg all_users 0
check "許可のあとで使えるユーザーから外すと、引き換えは 403" "[ \$(tok 'clientId=mtb&code=$C&codeVerifier=$V') = 403 ]"
signin jar3 "$U" user.pw "$(authurl "$CH")" > u.html
check "使えるユーザーに無いユーザーは許可画面を出さない" "grep -q 'mtb の接続が許可されていません' u.html"
cfg all_users 1
./mtb users delete "$UID_" --yes > /dev/null 2>&1

echo "== 設定はシステム管理者だけ"
P=pm$RANDOM; python3 -c "import secrets;print(secrets.token_urlsafe(16),end='')" > pm.pw; chmod 600 pm.pw
python3 -c "import json;print(json.dumps({'name':'$P','displayName':'PM','email':'$P@example.com','password':open('pm.pw').read(),'systemPermissions':['sign_in_cms','manage_plugins']}))" > pm.json
PM_ID=$(./mtb users create --user @pm.json --fields id --extract id 2>/dev/null); rm -f pm.json
saveconf() { # $1=jar $2=ユーザー $3=パスワードのファイル $4=data_api_url $5=allowed_callbacks
  rm -f "$1"; curl -s -c "$1" -b "$1" "$B" -o /dev/null
  printf %s "$(cat "$3")" | curl -s -c "$1" -b "$1" -H 'Sec-Fetch-Site: same-origin' --data-urlencode "username=$2" --data-urlencode "password@-" "$B" -o /dev/null
  curl -s -c "$1" -b "$1" "$B?__mode=cfg_plugins&blog_id=0" -o cfgp.html
  curl -s -c "$1" -b "$1" -H 'Sec-Fetch-Site: same-origin' --data-urlencode "__mode=save_plugin_config" --data-urlencode "plugin_sig=MtbConnect" \
    --data-urlencode "magic_token=$(magic cfgp.html)" --data-urlencode "data_api_url=$4" --data-urlencode "allowed_callbacks=$5" --data-urlencode "all_users=1" "$B" -o /dev/null
}
getcfg() { docker exec "$CONTAINER" perl -I/mt/lib -I/mt/extlib -e 'chdir "/mt"; use MT; MT->new; my $c=MT->component("MtbConnect")->get_config_hash("system"); print $c->{data_api_url}//""'; }
saveconf jpm "$P" pm.pw https://evil.example/mt-data-api.cgi https://evil.example/cb
check "プラグインの管理の権限だけでは Data API の URL を変えられない" "[ -z \"\$(getcfg)\" ]"
check "プラグインの管理の権限だけでは許可する戻り先も変えられない" "[ \"\$(getcb)\" = $SCB ]"
cfg all_users 0
resetconf() { curl -s -c "$1" -b "$1" "$B?__mode=cfg_plugins&blog_id=0" -o cfgp.html; curl -s -c "$1" -b "$1" -H 'Sec-Fetch-Site: same-origin' --data-urlencode "__mode=reset_plugin_config" --data-urlencode "plugin_sig=MtbConnect" --data-urlencode "magic_token=$(magic cfgp.html)" "$B" -o reset.html; }
getall() { docker exec "$CONTAINER" perl -I/mt/lib -I/mt/extlib -e 'chdir "/mt"; use MT; MT->new; my $c=MT->component("MtbConnect")->get_config_hash("system"); print $c->{all_users}//"既定"'; }
resetconf jpm
check "プラグインの管理の権限だけでは設定を初期化できない（使えるユーザーの制限が外れない）" "[ -n \"\$(magic cfgp.html)\" ] && [ \"\$(getall)\" = 0 ]"
saveconf jadm0 admin "$SECRET" '' ''
cfg all_users 0; resetconf jadm0
check "システム管理者は初期化できる" "[ \"\$(getall)\" = 1 ]"
saveconf jadm admin "$SECRET" https://api.example.com/mt-data-api.cgi ''
check "システム管理者は変えられる" "[ \"\$(getcfg)\" = https://api.example.com/mt-data-api.cgi ]"
check "システム管理者が studio の行を消して保存すると、許可する戻り先は空になる" "[ -z \"\$(getcb)\" ]"
cfgdel allowed_callbacks
cfg data_api_url ''
./mtb users delete "$PM_ID" --yes > /dev/null 2>&1

echo "== サインアウト"
check "サインアウトできる" "./mtb auth logout --profile mc > /dev/null 2>&1"
check "サインアウトのあとは API が通らない" "! ./mtb sites list --fields id > /dev/null 2>&1"

echo
echo "ok $pass / NG $fail"
[ "$fail" = 0 ]
