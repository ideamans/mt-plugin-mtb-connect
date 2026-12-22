# 手で試す（MtbConnect）

作業中の mtb とプラグインを、2つの環境で手で試すための道具。MT は mt-launcher のインスタンス `mtb-connect`
（MT 9.3.1・http://localhost:8093/mt/admin。ユーザー `admin`、パスワードは `../../mt-launcher/.secrets/mtb-connect/admin-password`）。

```bash
(cd ../../mt-launcher && ./launcher up mtb-connect --keep)   # MT が止まっていれば
./build.sh     # bin/mtb（この Mac 用）と Docker のイメージ mtb-connect-try を作る。mtb を直したら作り直す
```

## パターン1: この Mac（ブラウザが開き、戻りも自動）

```bash
./local.sh                 # 試験用の mtb・設定ディレクトリ（local-config/）でシェルが開く。いつもの mtb と設定には触れない
mtb profile add local      # 管理画面の URL に http://localhost:8093/mt/admin
```

「MtbConnect が導入されています。…サインインしますか？」で Enter → ブラウザで管理画面が開く → サインイン →
[許可する] → ブラウザに「mtb に戻ってください」と出て、ターミナルは Data API のバージョンの選択へ進む。

## パターン2: Docker の中（ブラウザを開けない。URL を手で開き、接続コードを貼り付ける）

```bash
./docker.sh                # Docker の中のシェル（mtb はインストール済み。exit でコンテナごと消える）
mtb profile add docker     # 管理画面の URL に http://localhost:8093/mt/admin
```

Linux で画面（DISPLAY）が無いので、mtb は自動で URL を表示する方式になる。URL を Mac のブラウザで開き、
[許可する] のあと画面に出る接続コード（`mtbc-…`）をコンテナの端末に貼り付ける。

**ネットワーク**: コンテナは mt-launcher の Docker ネットワークに入り、中で `localhost:8093` を MT のコンテナ
（`mt-launcher-mtb-connect:80`）へ socat で中継している。だから表示される URL は、コンテナの中でも Mac のブラウザでも
同じ `http://localhost:8093/…` で開ける。

## パターン3: mtb studio の模擬（管理画面の URL だけで始める）

studio（模擬）の `studio-mock/server.py` が作業環境の mtb を動かす。入れるのは管理画面の URL だけ。

1. MT のプラグインの設定（システム > プラグイン > MtbConnect > 設定）の「許可する戻り先の URL」に
   `http://localhost:9300/connect/callback` を入れて保存する
2. `python3 studio-mock/server.py` を起動し、**http://localhost:9300/** を開く（127.0.0.1 ではなく localhost）
3. 管理画面の URL を入れて [次へ]。studio が `?__mode=mtb_connect_info` で MtbConnect の有無を確かめる
   - **有れば**: 上に「MtbConnect で接続（おすすめ）」、下に「Webサービスパスワードで接続」（Data API の URL は推測した値・ユーザー名・パスワード）
   - **無ければ**: 下の欄だけ
   - Data API のバージョンはどちらも mtb が自動で検出し、いちばん新しいものを使う
4. [MT で許可して接続] → **別ウィンドウ**で MT の許可画面が開き、元の画面に黄色の確認コードが出る。許可画面の同じコードと
   「接続コードを次のサイトに送ります: localhost:9300」を確かめて [許可する]
5. 別ウィンドウは studio（模擬）の完了画面に戻り、元の画面へ知らせて**自動で閉じる**（`window.opener.postMessage` → `window.close()`）。
   元の画面に「接続しました」と `mtb users get me` の結果が出る。知らせが届かなくても、元の画面は2秒ごとに自分のサーバーへ
   結果を聞くので表示が進む（MT 側へのポーリングではない）

**他人に送られたリンクの場合**: 4 の「試験用: 他人にこのリンクを送った場合」の URL を、**別のブラウザ（またはプライベートウィンドウ）**で
開いて許可する。戻りが別のブラウザになるので、studio（模擬）は 403「接続しませんでした」を出して接続コードを捨てる。

**MtbConnect が無い場合**: 管理画面の URL に MT ではない URL（例 `http://localhost:9300/cgi/mt.cgi`）を入れると、下の欄だけになる。

試し終わったら「許可する戻り先の URL」を空に戻す。作業環境は `studio-mock/work/`（消してよい）。

## ついでに試せること

- `mtb auth logout` → `mtb auth login`（プロファイルがあれば、MtbConnect を見つけて許可へ進む）
- 許可画面で [キャンセル]
- 「MtbConnect が…サインインしますか？」で `n` → Webサービスパスワードの経路（admin の Webサービスパスワードは未発行なので、
  管理画面のユーザーの編集で発行してから）
- Data API の URL にわざと違う URL を入れる → 訂正を求められる
- プラグインの設定（システム > プラグイン > MtbConnect > 設定）で Data API の URL を変える → 登録の表示が変わる
  （値は mtb が実際に接続に使うので、試したら空欄に戻す）
