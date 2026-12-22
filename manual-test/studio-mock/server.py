#!/usr/bin/env python3
"""mtb studio の代わり（MT への接続の流れを手元で試すための模擬サーバー）。

  http://localhost:9300/  で開く（127.0.0.1 ではなく localhost。クッキーの持ち主を揃えるため）

流れ:
  1. 管理画面の URL だけを入れて [次へ]
  2. サーバーが管理画面の ?__mode=mtb_connect_info で MtbConnect の有無を確かめる
     - 有れば、上に「MtbConnect で接続」、下に「Webサービスパスワードで接続」（Data API の URL・ユーザー名・パスワード）
     - 無ければ、下の欄だけ（Data API の URL は管理画面の URL から推測した値を入れておく）
     どちらも Data API のバージョンは mtb が自動で検出し、いちばん新しいものを使う（選ばせない）
  3. MtbConnect: ボタン1つで別ウィンドウに MT の許可画面を開く。サーバーは作業環境の mtb で
     `mtb auth login --callback-url ... --state ...` を実行し、state をこのブラウザのクッキー（sid）に結び付けて覚える
  4. 許可すると MT が別ウィンドウを /connect/callback?code=...&state=... へ戻す。**state を始めたブラウザと、戻ってきた
     ブラウザのクッキーが同じときだけ** `mtb auth login --code` を実行する。違えば 403（他人に送られたリンクを許可させられた場合）
  5. 別ウィンドウは完了画面で本体のウィンドウへ postMessage で知らせ、window.close() で閉じる。
     本体のウィンドウは知らせ（届かなければ /status の確認）で結果を表示する
"""
import html, http.cookies, json, os, posixpath, secrets, shutil, subprocess, sys, urllib.parse, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
MTB = os.environ.get('MTB_BIN', os.path.join(HERE, '..', 'bin', 'mtb'))
WORK = os.path.join(HERE, 'work')
PORT = int(os.environ.get('PORT', '9300'))
CALLBACK = f'http://localhost:{PORT}/connect/callback'
PROFILE = 'studio'
STATES = {}   # state -> sid
RESULTS = {}  # sid -> 接続の結果（本体のウィンドウが /status で読む）
ADMIN = {}    # sid -> 管理画面の URL

STYLE = '''<style>
body{font-family:-apple-system,sans-serif;max-width:720px;margin:40px auto;padding:0 16px;color:#1f2328}
h1{font-size:1.4rem} h2{font-size:1.1rem;margin:0 0 .4em} .muted{color:#6e7781;font-size:.9rem}
.btn{display:inline-block;background:#2ea043;color:#fff;padding:.6em 1.2em;border-radius:6px;text-decoration:none;
font-weight:bold;border:0;font-size:1rem;cursor:pointer} .btn.sub{background:#f6f8fa;color:#1f2328;border:1px solid #d0d7de}
.card{border:1px solid #d0d7de;border-radius:8px;padding:16px 20px;margin:16px 0} .card.main{border:2px solid #2ea043}
.badge{display:inline-block;background:#FFD33D;color:#1F2328;border-radius:.25rem;padding:.1em .5em;font-family:monospace;
font-size:2rem;letter-spacing:.15em;font-weight:bold} pre{background:#f6f8fa;padding:12px;overflow:auto;font-size:.85rem}
label{display:block;margin:.6em 0 .2em;font-weight:bold;font-size:.9rem}
input[type=url],input[type=text],input[type=password]{width:100%;padding:.5em;font-size:1rem;box-sizing:border-box}
.ng{color:#cf222e} .or{text-align:center;color:#6e7781;margin:8px 0}
</style>'''


def page(title, body):
    return f'<!DOCTYPE html><html lang="ja"><head><meta charset="utf-8"><title>{title}</title>{STYLE}</head><body>' \
           f'<p class="muted">mtb studio（模擬）</p><h1>{title}</h1>{body}</body></html>'


def mtb(sid, *args, stdin=None):
    env = dict(os.environ, MTB_CONFIG_DIR=os.path.join(WORK, sid), MTB_LANG='ja', NO_COLOR='1')
    p = subprocess.run([MTB, *args], env=env, capture_output=True, text=True, timeout=60,
                       input=stdin if stdin is not None else '')
    return p.returncode, p.stdout, p.stderr


def has_mtbconnect(admin):
    """管理画面の URL だけで MtbConnect の有無を確かめる（サインイン不要の info）"""
    try:
        with urllib.request.urlopen(admin + '?__mode=mtb_connect_info', timeout=10) as r:
            j = json.loads(r.read().decode())
        return (j.get('result') or {}).get('plugin') == 'MtbConnect'
    except Exception:
        return False


def guess_data_api(admin):
    """管理画面の URL から Data API の URL を推測する（同じディレクトリの mt-data-api.cgi）"""
    u = urllib.parse.urlparse(admin)
    d = posixpath.dirname(u.path) if u.path.endswith('.cgi') or u.path.endswith('/admin') else u.path.rstrip('/')
    return urllib.parse.urlunparse((u.scheme, u.netloc, d.rstrip('/') + '/mt-data-api.cgi', '', '', ''))


def finish(title, msg):
    """別ウィンドウの完了画面。本体のウィンドウへ知らせて閉じる。閉じられなければ（ふつうのタブで開いたとき）案内を残す"""
    return page(title, f'''<p>{html.escape(msg)}</p>
<p id="manual" class="muted" hidden>このウィンドウを閉じて、元の画面に戻ってください。</p>
<p><button class="btn" onclick="window.close()">閉じる</button></p>
<script>
if (window.opener && !window.opener.closed) {{
  window.opener.postMessage({{ type: 'mtb-connect' }}, location.origin);   // 宛先は自分のオリジンに限る
}}
window.close();
setTimeout(function () {{ document.getElementById('manual').hidden = false; }}, 300);
</script>''')


def result_page(r):
    if r.get('state') == 'ok':
        return page('接続しました', f'''<pre>{html.escape(r["log"])}</pre>
<p>作業環境の mtb から <code>mtb users get me</code>:</p><pre>{html.escape(r["me"])}</pre><p><a href="/">最初から</a></p>''')
    if r.get('state') == 'canceled':
        return page('キャンセルしました', '<p><a href="/">最初から</a></p>')
    return page('接続できませんでした', f'<pre>{html.escape(r.get("log", ""))}</pre><p><a href="/">最初から</a></p>')


class H(BaseHTTPRequestHandler):
    def sid(self):
        c = http.cookies.SimpleCookie(self.headers.get('Cookie', ''))
        return c['sid'].value if 'sid' in c else None

    def send(self, code, body, sid=None, ctype='text/html; charset=utf-8'):
        b = body.encode()
        self.send_response(code)
        self.send_header('Content-Type', ctype)
        if sid:
            self.send_header('Set-Cookie', f'sid={sid}; Path=/; HttpOnly; SameSite=Lax')
        self.send_header('Content-Length', str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def form(self):
        n = int(self.headers.get('Content-Length', '0'))
        return {k: v[0].strip() for k, v in urllib.parse.parse_qs(self.rfile.read(n).decode()).items()}

    def do_GET(self):
        u = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(u.query)
        if u.path == '/':
            sid = self.sid() or secrets.token_hex(8)
            self.send(200, page('MT に接続する', f'''
<form method="post" action="/check">
<label>管理画面の URL</label>
<p><input type="url" name="admin_url" value="http://localhost:8093/mt/admin" required></p>
<p class="muted">ブラウザで MT の管理画面を開いたときのアドレスを、そのまま貼り付けてください。</p>
<p><button class="btn">次へ</button></p></form>
<p class="muted">このブラウザの作業環境: {sid}</p>'''), sid=sid)
        elif u.path == '/connect/callback':
            self.callback(q)
        elif u.path == '/status':
            self.send(200, json.dumps(RESULTS.get(self.sid() or '', {'state': 'none'})), ctype='application/json')
        elif u.path == '/done':
            self.send(200, result_page(RESULTS.get(self.sid() or '', {})))
        else:
            self.send(404, page('見つかりません', ''))

    def do_POST(self):
        sid = self.sid()
        if not sid:
            return self.send(400, page('最初の画面から開いてください', '<p><a href="/">戻る</a></p>'))
        if self.path == '/check':
            return self.check(sid, self.form())
        if self.path == '/api/start':
            return self.start(sid)
        if self.path == '/password':
            return self.password(sid, self.form())
        self.send(404, page('見つかりません', ''))

    # 2. 管理画面の URL から MtbConnect の有無を確かめ、接続の方法を出す
    def check(self, sid, f):
        admin = f.get('admin_url', '')
        if not admin.startswith(('http://', 'https://')):
            return self.send(400, page('管理画面の URL が正しくありません', '<p><a href="/">戻る</a></p>'))
        ADMIN[sid] = admin
        shutil.rmtree(os.path.join(WORK, sid), ignore_errors=True)  # 試すたびに作業環境のプロファイルを作り直す
        RESULTS.pop(sid, None)
        guessed = guess_data_api(admin)
        connect = has_mtbconnect(admin)
        top = f'''
<div class="card main">
  <h2>MtbConnect で接続（おすすめ）</h2>
  <p>この MT には MtbConnect が導入されています。MT の管理画面で許可するだけで接続できます。
  Webサービスパスワードは要りません。</p>
  <p><button class="btn" id="connect">MT で許可して接続</button></p>
  <div id="code" hidden>
    <p>確認コード <span class="badge" id="badge"></span></p>
    <p class="muted">別ウィンドウに MT の許可画面を開きました。<strong>同じ黄色のコード</strong>が出ていることを確かめてから
    [許可する] を押してください。許可すると、ここに結果が表示されます。</p>
    <details><summary class="muted">試験用: 他人にこのリンクを送った場合</summary>
    <p class="muted">下の URL を<strong>別のブラウザ（またはプライベートウィンドウ）</strong>で開いて許可すると、戻りが別のブラウザに
    なるので接続されないことを確かめられます。</p><pre id="url"></pre></details>
  </div>
  <p id="err" class="ng" hidden></p>
</div>
<p class="or">または</p>''' if connect else '''
<p class="muted">この MT には MtbConnect が導入されていないため、Webサービスパスワードで接続します。
MtbConnect（無料・MT 9 以上）を導入すると、管理画面で許可するだけで接続できるようになります。</p>'''
        bottom = f'''
<div class="card">
  <h2>Webサービスパスワードで接続</h2>
  <form method="post" action="/password">
    <label>Data API の URL</label>
    <input type="url" name="data_api_url" value="{html.escape(guessed)}" required>
    <p class="muted">管理画面の URL から推測しました。異なる場合は修正してください。Data API のバージョンは自動で確認します。</p>
    <label>ユーザー名</label><input type="text" name="username" autocomplete="username" required>
    <label>Webサービスパスワード</label><input type="password" name="password" autocomplete="current-password" required>
    <p class="muted">MT のユーザーの編集画面で発行するパスワードです（サインインのパスワードとは別）。</p>
    <p><button class="btn{' sub' if connect else ''}">接続する</button></p>
  </form>
</div>'''
        script = '''
<script>
document.getElementById('connect').addEventListener('click', function () {
  var btn = this, w = 640, h = 760;
  // ポップアップは押した瞬間に開かないと止められるので、先に空のウィンドウを開いてから許可の URL を入れる
  var win = window.open('about:blank', 'mtbconnect', 'popup,width=' + w + ',height=' + h +
    ',left=' + (window.screenX + (window.outerWidth - w) / 2) + ',top=' + (window.screenY + 60));
  btn.disabled = true;
  fetch('/api/start', { method: 'POST', credentials: 'same-origin' }).then(function (r) { return r.json(); }).then(function (s) {
    if (s.error) throw new Error(s.error);
    document.getElementById('badge').textContent = s.confirmationCode;
    document.getElementById('url').textContent = s.authorizeUrl;
    document.getElementById('code').hidden = false;
    if (win) { win.location = s.authorizeUrl; win.focus(); } else { location.href = s.authorizeUrl; }
    poll();
  }).catch(function (e) {
    if (win) win.close();
    btn.disabled = false;
    var el = document.getElementById('err'); el.textContent = e.message; el.hidden = false;
  });
});
function done() { location.href = '/done'; }
// 別ウィンドウの完了画面からの知らせ（同じオリジンからのものだけ）
window.addEventListener('message', function (e) {
  if (e.origin === location.origin && e.data && e.data.type === 'mtb-connect') done();
});
// 知らせが届かない場合（ウィンドウの関係が切れたとき）に備えて、自分のサーバーに結果を聞く（MT へは聞かない）
var polling = false;
function poll() {
  if (polling) return; polling = true;
  setInterval(function () {
    fetch('/status', { credentials: 'same-origin' }).then(function (r) { return r.json(); })
      .then(function (s) { if (s.state !== 'pending') done(); });
  }, 2000);
}
</script>''' if connect else ''
        self.send(200, page('接続の方法', f'<p class="muted">管理画面: {html.escape(admin)}</p>' + top + bottom + script +
                            '<p><a href="/">管理画面の URL を入れ直す</a></p>'))

    # 3. MtbConnect: 作業環境の mtb で許可を始める。許可の URL と確認コードを返す
    def start(self, sid):
        admin = ADMIN.get(sid)
        if not admin:
            return self.send(400, json.dumps({'error': '最初の画面からやり直してください'}), ctype='application/json')
        rc, out, err = mtb(sid, 'profile', 'add', PROFILE, '--admin-url', admin)
        if rc != 0 and 'すでに' not in err:
            return self.send(500, json.dumps({'error': err.strip()}), ctype='application/json')
        state = secrets.token_urlsafe(24)
        STATES[state] = sid
        RESULTS[sid] = {'state': 'pending'}
        rc, out, err = mtb(sid, 'auth', 'login', '--profile', PROFILE, '--callback-url', CALLBACK, '--state', state)
        if rc != 0:
            return self.send(500, json.dumps({'error': err.strip()}), ctype='application/json')
        self.send(200, out, ctype='application/json')

    # Webサービスパスワードで接続（バージョンは mtb が自動で検出する）
    def password(self, sid, f):
        shutil.rmtree(os.path.join(WORK, sid), ignore_errors=True)
        rc, out, err = mtb(sid, 'profile', 'add', PROFILE, '--base-url', f.get('data_api_url', ''),
                           '--admin-url', ADMIN.get(sid, ''))
        log = out + err
        if rc != 0:
            return self.send(400, result_page({'state': 'error', 'log': log}))
        rc, out, err = mtb(sid, 'auth', 'login', '--profile', PROFILE, '--username', f.get('username', ''),
                           '--password-stdin', stdin=f.get('password', ''))
        log += out + err
        if rc != 0:
            return self.send(400, result_page({'state': 'error', 'log': log}))
        _, me, _ = mtb(sid, 'users', 'get', 'me', '--fields', 'name,displayName,isSuperuser')
        RESULTS[sid] = {'state': 'ok', 'log': log, 'me': me}
        self.send(200, result_page(RESULTS[sid]))

    # 4. MT から戻ってきた（別ウィンドウ）
    def callback(self, q):
        state = q.get('state', [''])[0]
        owner = STATES.pop(state, None)
        sid = self.sid()
        if not owner:
            return self.send(400, page('接続できません', '<p class="ng">この接続は見つかりません（使用済みか、期限切れです）。</p><p><a href="/">最初から</a></p>'))
        if owner != sid:
            print(f'[拒否] state の持ち主 {owner} と、戻ってきたブラウザ {sid} が違う', file=sys.stderr)
            return self.send(403, page('接続しませんでした', '''
<p class="ng">このリンクは、別のブラウザで始められた接続のものです。</p>
<p>ご自身で始めた接続でなければ、誰かが送ってきたリンクを許可させられた可能性があります。接続コードは使わずに捨てました。</p>'''))
        if 'error' in q:
            RESULTS[sid] = {'state': 'canceled'}
            return self.send(200, finish('キャンセルしました', 'mtb は接続されていません。'))
        code = q.get('code', [''])[0]
        rc, out, err = mtb(sid, 'auth', 'login', '--profile', PROFILE, '--code', code)
        if rc != 0:
            RESULTS[sid] = {'state': 'error', 'log': err}
            return self.send(500, finish('接続できませんでした', '元の画面に理由を表示しました。'))
        _, me, _ = mtb(sid, 'users', 'get', 'me', '--fields', 'name,displayName,isSuperuser')
        RESULTS[sid] = {'state': 'ok', 'log': out + err, 'me': me}
        self.send(200, finish('接続しました', 'このウィンドウは自動で閉じます。'))

    def log_message(self, fmt, *a):
        # 接続コードをログに残さない（問い合わせ文字列を落とす）
        sys.stderr.write('%s\n' % (fmt % a).split('?')[0])


if __name__ == '__main__':
    os.makedirs(WORK, exist_ok=True)
    print(f'模擬 studio: http://localhost:{PORT}/   戻り先: {CALLBACK}')
    ThreadingHTTPServer(('127.0.0.1', PORT), H).serve_forever()
