#!/usr/bin/env python3
"""mtb を疑似端末で動かし、最後の画面を色付きの HTML にする（端末のスクリーンショット用）。

  term.py <出力.html> <題> <台本.json> -- mtb の引数...

台本は [[待つ文字列, 送るキー], ...]。キーの "\\r" は Enter。送るキーが "@file:<パス>" なら、そのファイルが
現れるまで待ってから中身＋Enter を送る（別の手順が用意する接続コードなど）。
端末は暗い背景として答える（lipgloss の明暗の問い合わせ）。pyte で画面を組み立て、色・太字・下線を写す。
"""
import html, json, os, pty, select, sys, time, fcntl, termios, struct
import pyte

COLS, ROWS = 118, 60
out, title, script_path = sys.argv[1], sys.argv[2], sys.argv[3]
argv = sys.argv[sys.argv.index('--') + 1:]
script = json.load(open(script_path)) if script_path != '-' else []

screen = pyte.Screen(COLS, ROWS)
stream = pyte.ByteStream(screen)
pid, fd = pty.fork()
if pid == 0:
    os.execvp(argv[0], argv)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack('HHHH', ROWS, COLS, 0, 0))

buf, step, mark, t0 = b'', 0, 0, time.time()
while time.time() - t0 < 90:
    r, _, _ = select.select([fd], [], [], 0.05)
    if r:
        try:
            x = os.read(fd, 65536)
        except OSError:
            break
        if not x:
            break
        buf += x
        if os.environ.get('TERM_LOG'):  # 別の手順が出力を読めるように（URL を拾うなど）
            with open(os.environ['TERM_LOG'], 'ab') as f:
                f.write(x)
        if b'\x1b]11;?' in x:
            os.write(fd, b'\x1b]11;rgb:0d0d/1111/1717\x1b\\')
        if b'\x1b[6n' in x:
            os.write(fd, b'\x1b[1;1R')
        stream.feed(x)
    if step < len(script):
        want, keys = script[step]
        if want.encode() in buf[mark:]:
            if keys.startswith('@file:'):
                path = keys[6:]
                while not os.path.exists(path) and time.time() - t0 < 90:
                    time.sleep(0.2)
                keys = open(path).read().strip() + '\r'
            time.sleep(0.6)
            for ch in keys:  # 1文字ずつ（huh の入力欄が取りこぼさないように）
                os.write(fd, ch.encode())
                time.sleep(0.01)
            mark = len(buf)
            step += 1
try:
    os.waitpid(pid, 0)
except ChildProcessError:
    pass

FG = {'default': '#e6edf3', 'black': '#484f58', 'red': '#ff7b72', 'green': '#3fb950', 'brown': '#d29922', 'yellow': '#d29922',
      'blue': '#58a6ff', 'magenta': '#bc8cff', 'cyan': '#39c5cf', 'white': '#b1bac4'}


def color(c, default):
    if c == 'default':
        return default
    if len(c) == 6 and all(ch in '0123456789abcdefABCDEF' for ch in c):
        return '#' + c
    return FG.get(c, default)


rows = []
for y in range(ROWS):
    line = screen.buffer[y]
    spans, cur, text = [], None, ''
    for x in range(COLS):
        ch = line[x]
        if ch.data == '':  # 全角文字の後ろ半分
            continue
        style = (color(ch.fg, FG['default']), color(ch.bg, None) if ch.bg != 'default' else None, ch.bold, ch.underscore)
        if style != cur:
            if text:
                spans.append((cur, text))
            cur, text = style, ''
        text += ch.data
    spans.append((cur, text))
    s = ''.join(
        f'<span style="color:{st[0]};{"background:" + st[1] + ";" if st[1] else ""}{"font-weight:bold;" if st[2] else ""}'
        f'{"text-decoration:underline;" if st[3] else ""}">{html.escape(t)}</span>' for st, t in spans if t)
    rows.append((s, ''.join(t for _, t in spans).rstrip()))
while rows and not rows[-1][1]:
    rows.pop()
body = '\n'.join(s for s, _ in rows)
show = os.environ.get('SHOW_CMD')
if show:  # 打ったコマンドの行（シェルのプロンプトは pty に出ないので足す）
    body = f'<span style="color:#7ee787;font-weight:bold">$</span> {html.escape(show)}\n' + body

open(out, 'w').write(f'''<!DOCTYPE html><html><head><meta charset="utf-8"><style>
body{{margin:0;padding:24px;background:transparent;font-family:-apple-system,sans-serif}}
.win{{display:inline-block;background:#0d1117;border-radius:10px;box-shadow:0 8px 30px rgba(0,0,0,.35);overflow:hidden;min-width:760px}}
.bar{{background:#21262d;padding:9px 14px;color:#8b949e;font-size:12px;text-align:center;position:relative}}
.dots{{position:absolute;left:14px;top:10px}} .dots i{{display:inline-block;width:11px;height:11px;border-radius:50%;margin-right:6px}}
pre{{margin:0;padding:16px 20px 20px;font:14px/1.5 "SF Mono",Menlo,"Hiragino Sans",monospace;color:#e6edf3;white-space:pre}}
</style></head><body><div class="win" id="shot"><div class="bar"><span class="dots"><i style="background:#ff5f57"></i><i style="background:#febc2e"></i><i style="background:#28c840"></i></span>{html.escape(title)}</div><pre>{body}</pre></div></body></html>''')
print('wrote', out, file=sys.stderr)
