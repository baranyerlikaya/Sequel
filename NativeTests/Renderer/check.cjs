const {chromium}=require("playwright"), fs=require('fs'), assert=require("assert")
;(async()=>{
const browser=process.env.WEBKIT?await require("playwright").webkit.launch():await chromium.launch({executablePath:process.env.CHROMIUM||'/usr/bin/chromium'})
try {
const page=await browser.newPage({viewport:{width:335,height:680},colorScheme:'dark'})
page.on("pageerror",console.error)
await page.setContent(fs.readFileSync('page.html','utf8'))
for(const lib of ['ChatRender','ChatDiagram'])await page.evaluate(fs.readFileSync('../../SequelNative/Assets.xcassets/'+lib+'.dataset/bundle.txt','utf8')+';void 0')
const draw=(input,live=false)=>page.evaluate(([s,l])=>window.draw(s,17,5,l),[input,live])
const calculus=fs.readFileSync("calculus.md","utf8")
for (const width of [320,375,430,760]) {
 await page.setViewportSize({width,height:480})
 await draw(calculus)
 assert.equal(await page.locator("main math").count(),3)
 assert.equal(await page.locator("math[display=block] munder, math[display=block] msub").count()>=2,true)
 assert.equal(await page.locator("main .katex-error").count(),0)
 assert((await page.innerText("main")).includes("required inequality"))
 assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth))
}
if(process.env.CALCULUS) {
 const style=await page.addStyleTag({content:"html{background:black;padding:22px}"})
 await page.screenshot({path:process.env.CALCULUS})
 await style.evaluate(el=>el.remove())
}
await page.setViewportSize({width:335,height:680})
for (const formula of [
  "Before\n$$x^2$$\nAfter",
  "Before\n[\n\\frac{1}{2}\n]\nAfter",
  "Before \\[x^2\\] After",
  "Before\n\\begin{align*}x&=y\\\\y&=z\\end{align*}\nAfter",
  "Before\n```math\n\\sqrt{x}\n```\nAfter",
  "Before\n\\[x^2\\] After"
]) {
 await draw(formula)
 assert.equal(await page.locator("math[display=block]").count(),1,formula)
 assert((await page.innerText("main")).includes("After"))
}
await draw("A `\\[x^2\\]` and $20.\n```js\n\\[x^2\\]\n```")
assert.equal(await page.locator("math").count(),0)
await draw('Pending $$x^',true)
await draw('Pending $$x^2$$',true)
assert.equal(await page.locator('msup').count(),1)
await draw('Long equation\n\\['+'x+'.repeat(80)+'y\\]\nAfter')
assert(await page.locator('.formula').evaluate(el=>el.scrollWidth>el.clientWidth))
assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth))
await draw('Compare $20 and $35. Then \\(x^2\\).')
assert.equal(await page.locator('math').count(),1)
await draw('> State the limit\n> \\[\n> \\lim_{n\\to\\infty} a_n\n> \\]')
assert.equal(await page.locator('blockquote math').count(),1)
await draw('Price list\n[\n1, 2, 3\n]')
assert.equal(await page.locator('math').count(),0)
await draw('\\[\\href{javascript:alert(1)}{bad}\\]')
assert.equal(await page.locator('a,script').count(),0)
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
