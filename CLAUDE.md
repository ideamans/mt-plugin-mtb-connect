# CLAUDE.md — mt-plugin-mtb-connect

mtb を MT の管理画面で「許可」するだけで接続する**無料の** MT プラグイン（`plugins/MtbConnect`。Perl）。
**フリーウェア**（無料・導入は自由だが OSS ではない。改変・再配布は不可）。MtbPro と同じく、リポジトリは public・zip は GitHub の Releases で配る。
**ライセンス表記を MIT や OSS のものにしない**（2026-12-22 決定）。
**表示名は「mtb Connect」**（サイト・案内・プラグインの一覧・画面の文言・mtb の出力）。**ID・フォルダ・zip・Perl のパッケージは「MtbConnect」**（`config.yaml` の `id`/`key`、`mtb_connect_info` の `plugin` の値は mtb が識別に使うので変えない。2026-12-22）。ドキュメントは www.mtbcli.com の `/connect/`（mtb Pro と同じく独立したコーナー）。
Webサービスパスワードを使わない。設計の経緯は harness の `plans/mtb-connect.md`、使い方と仕組みは README。

**mtb 側と2つで1組。** 口（管理画面の `__mode=mtb_connect_info`・`mtb_connect_authorize`・`mtb_connect_token` の入出力・
接続コードの形 `mtbc-` ＋32文字）を変えたら、`../mtb` の `internal/api/connect.go`・`internal/cmd/connect.go` と
`internal/llmdocs/00-guide.md`「管理画面で許可してサインインする」も直す。mtb は特定の版ではなくこの約束に合わせている。

## 構成

| ファイル | 中身 |
| --- | --- |
| `config.yaml` | 設定（使えるユーザー・Data API の URL）・設定画面・説明文と訳。`applications` の中身はコード（`cms` の1段下） |
| `lib/MtbConnect/Plugin.pm` | 登録。**MT 9 未満では何も登録せず、説明文を「MT 9 以上に」に替える** |
| `lib/MtbConnect/CMS.pm` | 許可画面と接続コードの発行、`mtb_connect_info`・`mtb_connect_token`（JSON） |
| `lib/MtbConnect/Session.pm` | 接続コードの引き換え。セッションとアクセストークンを本体の `make_session`・`make_access_token` と同じ中身で作る。Data API の URL |
| `lib/MtbConnect/Code.pm` | 接続コード（`MT::Session` の種別 `MC`・SHA-256・5分・使い捨て）と PKCE |
| `lib/MtbConnect/Settings.pm` | 使えるユーザー（MtbPro の「使えるユーザー」と同じ形。ID で照合）・Data API の URL |
| `tmpl/authorize.tmpl` | 許可画面（`layout/chromeless.tmpl`。サインイン画面と同じ枠で、メニューを出さない） |
| `e2e/run.sh` | 通しの試験（`make e2e`）。ブラウザの代わりに curl、ブラウザ方式は偽の `open` |

## 守ること（実際に踏んだもの）

- **許可を `validate_magic` で判定しない。** 本体の `validate_magic` は、サインインした直後の POST（サインイン画面が
  このモードの値を引き継いで送り直す）をそれだけで通す。使うと**許可画面を見ないまま接続コードが出る**（最初の版で起きた）。
  [許可する] の値と `magic_token`（`current_magic`）の一致を自前で見る
- **口を Data API に置かない。** プロファイルを作る時点で mtb が知っているのは管理画面の URL だけなので、管理画面のモードにする
  （最初の版は Data API に置いていて、Data API の URL を先に聞く必要があった）
- **`applications` そのものをコードの文字列にしない。** 本体の `MT::Component::callbacks` がハッシュとして読み、MT ごと起動しない。
  1段下（`cms`）をコードにする
- **管理画面の JSON（`json_result`）に `boolean` のオブジェクトを入れない。** `to_json` が書けず、200 で本文が空になる（`\1` を使う）
- **Data API の URL を求める `$app->base` に `NoHostCheck` を付けない。** 付けると、引き換えに来た人が Host ヘッダで好きなホストの
  URL を返させられる（セキュリティレビューで指摘）。信頼できないホストなら空を返し、mtb が管理画面の URL から推測する
- **設定の保存はシステム管理者だけ**（`Settings::can_edit`）。MT 本体は「プラグインの管理」の権限でも保存させるが、
  この設定は「誰が接続できるか」と「トークンの送り先」を決める
- **確認コード（`Code::verify_code`）は mtb の `api.VerifyCode` と同じ計算。** 片方だけ変えると一致しなくなる（両方のテストが
  同じ入力 → `RCTN-CQQC` を見ている）。**色も揃える**: 許可画面の札（`tmpl/authorize.tmpl`）と mtb の端末の札
  （`internal/prompt/theme.go` の `VerifyCodeBackground`・`VerifyCodeForeground`）は同じ黄色。同じ色の札を見比べることで、何を照らし合わせるのかが伝わる
- **許可する戻り先（`allowed_callbacks`）の既定値は mtb studio の戻り先（`https://studio.mtbcli.com/connect/callback`）**（0.2.0〜・2026-12-26 決定。別のチェックボックスは作らず既定値にした）。
  システム管理者が行を消せば信頼しない。0.1.0 で一度設定を保存した MT は空で保存されているので、既定値は入らない。
  これも完全一致。**studio が state をブラウザのセッションに結び付けて照合することが前提**なので、studio 側の実装でこれを外さない。
  studio の戻り先の URL を変えるときは `config.yaml` の default・`Settings.pm` の `$MTB_STUDIO_CALLBACK`・e2e を一緒に直して、プラグインを出し直す
- **Web サービスの戻り先（`allowed_callbacks`）は完全一致だけ。** 前方一致やホストだけの一致にしない。リンクを作る人が戻り先を
  選べると、他人に許可させたリンクの接続コードが自動で届く。受け取る側（studio）は state を始めたブラウザのセッションに結び付けて
  確かめる（`manual-test/studio-mock/server.py`。プラグインからは確かめられないので README の守りに書いてある）
- **リモート方式にポーリングを足さない。** 他人が作った URL を踏まされて許可すると、相手が待っているだけで
  セッションを取れてしまう（デバイスコード方式のフィッシング）。接続コードは許可した本人の画面にしか出さない。
  mtb studio との連携でポーリングが要るときは、申請した側の確認（番号の照合など）と組みで設計する（`plans/mtb-connect.md`）
- 引き換えのときにユーザーの状態・`sign_in_data_api`・使えるユーザーを**確かめ直す**（許可から引き換えまでの間に外された人を通さない）
- `config.yaml` の値に `: ` を含めるなら引用符で囲む（読めないと MT ごと起動しない）

## 試験

mt-launcher のインスタンス `mtb-connect`（MT 9.3.1・8093）に、このディレクトリがそのままマウントされる
（instance.env の `MTBCONNECT=1`）。直したら `docker restart mt-launcher-mtb-connect` で読み直す。`make e2e` は隣の `../mtb` をビルドして使う。
MT 8 での表示はインスタンス `mt8`（8108）を `MTBCONNECT=1 ./launcher up mt8 --keep` で起動して見る（プラグイン一覧の説明文と、`?__mode=mtb_connect_info` が JSON を返さないこと）。
