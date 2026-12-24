const {chromium}=require("playwright"), fs=require('fs'), assert=require("assert")
;(async()=>{
const browser=await chromium.launch({executablePath:process.env.CHROMIUM||'/usr/bin/chromium'})
try {
const page=await browser.newPage({viewport:{width:335,height:680},colorScheme:'dark'})
page.on("pageerror",console.error)
await page.setContent(fs.readFileSync('page.html','utf8'))
for(const lib of ['ChatRender','ChatDiagram'])await page.evaluate(fs.readFileSync('../../SequelNative/Assets.xcassets/'+lib+'.dataset/bundle.txt','utf8')+';void 0')
const draw=(input,live=false)=>page.evaluate(([s,l])=>window.draw(s,17,5,l),[input,live])
await draw('Pending $$x^',true)
await draw('# Title\n\nInline $x^2$ and \\(a+b\\)\n\n$$\\frac{1}{2}$$\n\n\\[\\begin{pmatrix}1&2\\\\3&4\\end{pmatrix}\\]\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\n```js\nconst x = 3\n```\n\n```mermaid\ngraph LR\n A --> B\n```\n\n<script>alert(1)</script>\n![private](https://example.org/track)')
for(const sel of ['h1','msup','mfrac','mtable','td','.hljs-keyword','main svg'])assert(await page.locator(sel).count(),sel)
assert.equal(await page.locator("main img, main script").count(),0)
assert(await page.evaluate(()=>document.documentElement.scrollWidth<=335))
if(process.env.PREVIEW) {
await page.setViewportSize({width:520,height:640})
await draw('## Matris ve determinant\n\nİki satırlı bir matrisin determinantı $ad-bc$ ile hesaplanır.\n\n$$A = \\begin{pmatrix}2 & 3 \\\\ 1 & 4\\end{pmatrix}, \\quad \\det(A)=8-3=5$$\n\n| İşlem | Sonuç |\n| --- | --- |\n| Determinant | 5 |\n| İz | 6 |\n\n### Swift\n\n```swift\nlet determinant = 2 * 4 - 3 * 1\nprint(determinant)\n```\n\n```mermaid\ngraph LR\n A[Matris] --> B[Hesapla] --> C[Sonuç: 5]\n```')
await page.addStyleTag({content:"html{background:#000;padding:24px}"}); await page.screenshot({path:process.env.PREVIEW,fullPage:true})}
await page.emulateMedia({colorScheme:"light"})
await draw("## Light mode\n\n- one\n- two\n\n> quote\n\n$$x^2$$")
assert.equal(await page.locator("li").count(),2)
assert(await page.locator("blockquote").count())
await draw('Test '.repeat(10000))
assert((await page.innerText('main')).length>49000)
console.log("Render checks passed")
} finally {await browser.close()}
})()
