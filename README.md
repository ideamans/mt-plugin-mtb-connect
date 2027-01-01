# mtb Connect（MtbConnect）

[mtb](https://www.mtbcli.com/)（Movable Type Builder CLI）を、Movable Type の管理画面で **「許可」するだけで**接続する
無料のプラグインです。**Webサービスパスワードを発行・控える必要がなくなります。**

![mtb profile add で mtb Connect を使って登録する](https://www.mtbcli.com/images/connect/profile-add.webp)

![許可の画面。端末と同じ確認コードが黄色で出る](https://www.mtbcli.com/images/connect/browser-consent.webp)

**利用者向けのドキュメント（導入・設定・SSH の先やエージェントからの使い方・確認コード）は
<https://www.mtbcli.com/connect/> にあります。** この README は仕組みと開発者向けの説明です。

利用者が知っておく必要があるのは管理画面の URL だけです。Data API の URL はプラグインが mtb に伝えます。

- **Movable Type 9 以上**が必要です。MT 8 以前では何もせず、プラグインの一覧に「MT 9 以上にアップグレードしてください」と出ます
- **無料でご利用いただけます**（導入は自由。オープンソースではないため、改変・再配布はできません。`LICENSE`）

## 導入

`MtbConnect` ディレクトリを MT の `plugins/` に配置します（[Releases](https://github.com/ideamans/mt-plugin-mtb-connect/releases) の zip を展開したもの）。
テーブルを追加しないため、アップグレードの操作は不要です。

## 使い方（mtb 側）

| 場面 | コマンド | 動作 |
| --- | --- | --- |
| プロファイルの登録 | `mtb profile add` | 管理画面の URL を入力すると、mtb Connect を検出して許可を求める。Data API の URL もプラグインから取得する |
| 手元の PC | `mtb auth login` | ブラウザで管理画面が開く。[許可する] をクリックすると mtb に戻り、サインインが完了する |
| SSH の先・画面の無いサーバ | `mtb auth login`（または `--no-browser`） | URL を表示する。スマートフォンや別の PC で開いて許可し、画面の接続コード（`mtbc-…`）を貼り付ける |
| エージェント・スクリプト（端末なし） | `mtb auth login` → `mtb auth login --code mtbc-…` | 1回目は URL を表示して終了コード 2。許可して表示された接続コードを2回目に渡す |
| Web サービス（mtb studio など） | `mtb auth login --callback-url <URL> --state <値>` → `mtb auth login --code mtbc-…` | 1回目は許可の URL と確認コードを JSON で出す。許可すると接続コードが戻り先へ届くので、それで2回目を実行する。戻り先は設定「許可する戻り先の URL」にあるものだけ（既定値は mtb studio） |

作成されるのは、Webサービスパスワードでサインインしたときと同じ Data API のセッションです。`mtb auth logout` で削除されます。

## 設定（システム > プラグイン > mtb Connect > 設定）

**Data API の URL**: 許可したユーザーの mtb に伝える Data API の URL です。空欄の場合は、MT の設定（`CGIPath`・`DataAPIScript`）
から求めた URL を使います（設定画面に薄い文字で表示）。リバースプロキシの背後にある場合や、Data API を別の URL で提供している場合に設定してください。
末尾の `/v7` などは保存時に取り除きます。

**許可する戻り先の URL**（既定値は mtb studio の `https://studio.mtbcli.com/connect/callback`）: 許可したあとに接続コードを直接受け取ってよい Web サービスの URL を、1行に1つ。
既定値の mtb studio は、`state` を接続を始めたブラウザのセッションに結び付けて照合するので、他人が始めたリンクを許可させられてもコードは捨てられます。
行を消すと、studio からの接続は接続コードの貼り付け（リモート方式）だけになります。
**完全に一致するものだけ**を許可します（末尾の `/` や大文字小文字の違いも別物）。`?` や `#` を含む URL は保存しません。
空のまま（既定）なら、戻り先は mtb のブラウザ方式（`127.0.0.1`）だけです。

**使えるユーザー**: 「全員に許可する」（既定）か、サインイン名を1行に1人ずつ入力するか。
どちらの場合も、**Data API へのサインインのシステム権限（`sign_in_data_api`）を持つユーザー**しか接続できません。

## 仕組み

OAuth 2.0 の認可コード＋PKCE（S256）と同じ形です。

1. mtb が管理画面の `__mode=mtb_connect_authorize` を開く（`client`・`code_challenge`、ブラウザ方式なら `callback`・`state`）
2. 利用者がサインインして [許可する]。プラグインが**接続コード**（5分・使い捨て）を作り、`callback` へ戻す（ブラウザ方式）か画面に出す（リモート方式）
3. mtb が管理画面の `POST ?__mode=mtb_connect_token`（`code`・`codeVerifier`・`clientId`）で引き換える。プラグインは Data API のセッション
   （remember）とアクセストークン、Data API の URL を返す。以後の `POST /token`・`DELETE /authentication` は MT 本体のまま

**口はすべて管理画面の URL にあります**（Data API には足さない）。プロファイルを作る時点で利用者が知っているのは
管理画面の URL だけで、Data API の URL は許可のあとにプラグインが伝えるためです。

| 口（管理画面の `__mode`） | サインイン | 中身 |
| --- | --- | --- |
| `mtb_connect_info`（GET） | 不要 | 導入されているか（JSON） |
| `mtb_connect_authorize` | 必要 | 許可画面・接続コードの発行 |
| `mtb_connect_token`（POST） | 不要 | 接続コードの引き換え（JSON。セッション・アクセストークン・Data API の URL） |

守り:

- mtb の端末と許可画面に同じ**確認コード**（`XXXX-XXXX`）を出す。`code_challenge` の SHA-256 から両者が同じ計算で作る
  （母音を除いた子音20字）。他人から送られたリンクを許可させられる攻撃（フィッシング）に、利用者が気づけるようにする
- 画面に出た接続コードには「他人に教えないでください」と書く（教えた相手が、そのコードを求めた mtb なら引き換えられる）
- 「接続するコンピューター」は mtb が名乗った名前（確かめようがない）なので、使える文字をホスト名程度に絞る。照合は確認コードで行う
- 設定を変えられるのはシステム管理者だけ（MT は「プラグインの管理」の権限でもプラグインの設定を保存・初期化させるが、受け付けない）
- Data API の URL を MT の設定から求めるときは、信頼できるホスト（`TrustedHosts`）の Host ヘッダだけを使う。分からなければ返さない
  （mtb は管理画面の URL から推測し、プラグインが別のホストを返しても自動では採らない）

- 戻り先は `http://127.0.0.1`・`[::1]` のポート付き（`localhost` と問い合わせ文字列は不可）か、設定「許可する戻り先の URL」（既定値は mtb studio）と完全に一致するものだけ。
  リンクを作る人が戻り先を選べると、他人に許可させたリンクの接続コードが自動で手元に届いてしまう。許可画面には送り先のホストを出す
- **Web サービスの戻り先は、戻ってきたブラウザが接続を始めたブラウザと同じかを確かめること**（Web サービス側の責任）。
  mtb の `--state` を始めたブラウザのセッションに結び付け、違えば接続コードを捨てる。これが無いと、攻撃者が自分の作業環境で
  始めたリンクを他人に許可させたとき、コードが攻撃者の作業環境に入る。模擬の実装は `manual-test/studio-mock/server.py`
- 接続コードは SHA-256 で `mt_session`（種別 `MC`）に置き、コードそのものは保存しない。引き換えに来たら照合の成否にかかわらず消す。
  同時に2回引き換えようとしても、通るのは1回だけ
- PKCE があるので、画面に出た接続コードが漏れても、それを求めた mtb 以外は引き換えられない
- 許可は [許可する] の値と `magic_token` の一致が揃った POST だけ（サインインの直後の送り直しでは許可しない）
- 引き換えのときにも、ユーザーが有効か・ロックされていないか・`sign_in_data_api`・使えるユーザーかを確かめ直す
- 許可と引き換えは MT のログに残る
- Data API の URL は `mtb_connect_info`（誰でも呼べる）では返さず、引き換えの応答（許可した本人）にだけ含める

## スクリーンショット

www.mtbcli.com の画像（`../web/public/images/connect/`）は `docs/screenshots/shoot.sh` で撮り直す。手元の MT（mt-launcher の
`mtb-connect`）を相手に、架空のユーザー（山田 花子）で実際に許可し、端末の画面は疑似端末で mtb を動かして pyte で色ごと写す。
手元の Mac のホスト名は `my-laptop` に置き換える。画面や文言を変えたら撮り直す。

## 試験

```bash
(cd ../mt-launcher && ./launcher up mtb-connect --keep)   # MT 9.3.1（localhost:8093）
make check   # 構文
make test    # 共有部品（lib/MtbConnect/Shared/）の単体の試験
make e2e     # 通し（リモート方式・ブラウザ方式・守り・ユーザー・サインアウト）
```
