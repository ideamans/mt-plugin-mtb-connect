// ブラウザ側のスクリーンショット（Playwright）。shoot.sh から呼ぶ。
//
//   node browser.mjs approve <許可の URL> <名前>   サインイン → 許可画面を撮る → [許可する] → 結果の画面を撮る
//                                                  （リモート方式なら接続コードを $OUT/<名前>.code に書く）
//   node browser.mjs settings <名前>               プラグインの設定画面
//   node browser.mjs plugins <名前>                プラグインの一覧（MtbConnect の行）
//   node browser.mjs html <HTML> <名前>             term.py が作った端末の画面
//
// サインインするのは撮影用の架空のユーザー（hanako / 山田 花子。demo-user.pl）。設定と一覧は管理者で開く。
// 写真に手元の Mac のホスト名が写らないよう、mtb が名乗る名前の中のホスト名だけ my-laptop に置き換える。
import { chromium } from 'playwright'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const OUT = process.env.OUT
const ADMIN = process.env.MT_ADMIN_URL || 'http://localhost:8093/mt/admin'
const CHROME =
  process.env.CHROME ||
  `${os.homedir()}/Library/Caches/ms-playwright/chromium-1255/chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing`
const [cmd, a1, a2] = process.argv.slice(2)

const browser = await chromium.launch({ executablePath: fs.existsSync(CHROME) ? CHROME : undefined })
// 設定画面は MT の固定ヘッダーより背が高くなるので、窓を縦に広げて1画面に収める
const ctx = await browser.newContext({ viewport: { width: 1280, height: process.argv[2] === 'settings' ? 1600 : 860 }, deviceScaleFactor: 2, locale: 'ja-JP' })
const page = await ctx.newPage()

async function shot(name, opts = {}) {
  const file = path.join(OUT, `${name}.png`)
  await page.screenshot({ path: file, ...opts })
  console.error('shot', file)
}

// 枠のある入れ物（サインイン画面と同じ枠）だけを、周りに少し余白を付けて撮る
async function shotCard(name, inner) {
  const box = await page.evaluate((sel) => {
    let el = document.querySelector(sel)
    while (el && el !== document.body) {
      const cs = getComputedStyle(el)
      if (parseFloat(cs.borderTopWidth) > 0 && el.getBoundingClientRect().width > 480 && el.getBoundingClientRect().width < window.innerWidth - 40) {
        const r = el.getBoundingClientRect()
        return { x: r.x + scrollX, y: r.y + scrollY, width: r.width, height: r.height }
      }
      el = el.parentElement
    }
    return null
  }, inner)
  const pad = 24
  const opts = box
    ? { clip: { x: Math.max(0, box.x - pad), y: Math.max(0, box.y - pad), width: box.width + pad * 2, height: box.height + pad * 2 }, fullPage: true }
    : { fullPage: true }
  await shot(name, opts)
}

async function signIn(user, passFile) {
  await page.fill('#username', user)
  await page.fill('#password', fs.readFileSync(passFile, 'utf8').trim())
  await Promise.all([page.waitForLoadState('load'), page.click('button[type=submit]')])
}

function hideHost() {
  return page.evaluate((host) => {
    const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT)
    for (let n; (n = w.nextNode()); ) if (n.nodeValue.includes(host)) n.nodeValue = n.nodeValue.split(host).join('my-laptop')
  }, os.hostname().replace(/\.local$/, ''))
}

try {
  if (cmd === 'approve') {
    await page.goto(a1)
    await signIn('hanako', process.env.USER_PW)
    await page.waitForSelector('button[name=approve]')
    await hideHost()
    await shotCard(`${a2}-consent`, 'button[name=approve]')
    await Promise.all([page.waitForLoadState('load'), page.click('button[name=approve]')])
    await page.waitForTimeout(500)
    const code = await page.$('#mtb-connect-code')
    if (code) {
      fs.writeFileSync(path.join(OUT, `${a2}.code`), await code.inputValue())
      await shotCard(`${a2}-done`, '#mtb-connect-code')
    } else {
      await page.waitForSelector('h1')
      await shotCard(`${a2}-done`, 'h1')
    }
  } else if (cmd === 'settings' || cmd === 'plugins') {
    await page.goto(ADMIN)
    await signIn('admin', process.env.ADMIN_PW)
    await page.waitForLoadState('networkidle')
    await page.goto(`${ADMIN}?__mode=cfg_plugins&blog_id=0`)
    const head = page.locator('a[id^="plugin-"]:has-text("mtb Connect")').first()
    const panel = page.locator('.mt-pluginpanel', { has: head }).first()
    if (cmd === 'settings') {
      await head.click()
      const id = await head.getAttribute('id')
      await page.click(`#${id}-config-tab`)
      await page.waitForTimeout(600)
    }
    await panel.scrollIntoViewIfNeeded()
    await panel.screenshot({ path: path.join(OUT, `${a1}.png`) })
    console.error('shot', a1)
  } else if (cmd === 'html') {
    await page.goto('file://' + path.resolve(a1))
    await hideHost()
    await page.locator('#shot').screenshot({ path: path.join(OUT, `${a2}.png`), omitBackground: true })
    console.error('shot', a2)
  }
} finally {
  await browser.close()
}
