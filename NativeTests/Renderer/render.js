import MarkdownIt from "markdown-it"
import tex from "markdown-it-texmath"
import katex from "katex"
import hl from "highlight.js/lib/common"

const math={trust:false,throwOnError:false,strict:"ignore",output:"mathml",maxExpand:500,maxSize:20}
const md=new MarkdownIt({html:false,breaks:true,highlight:(code,lang)=>
  lang && hl.getLanguage(lang) && code.length<50000 ? hl.highlight(code,{language:lang,ignoreIllegals:true}).value : ""})
// A display can interrupt prose without a blank line. Parse it as a Markdown
// block so backslash escapes never run first and fenced code remains literal.
const inline = tex.mergeDelimiters(["brackets","dollars"]).inline
for(const rule of inline) {
  md.inline.ruler.before("escape",rule.name,tex.inline(rule))
}
function formula(source, display) {
  const clean=source.trim().replace(/^\\begin\{(align\*?|gather\*?|equation\*?)\}([\s\S]*)\\end\{\1\}$/,(_,env,body)=>{
    if(env.startsWith("equation"))return body
    const mode=env.startsWith("align")?"aligned":"gathered"
    return "\\begin{"+mode+"}"+body+"\\end{"+mode+"}"
  })
  try {
    const markup=katex.renderToString(clean,{...math, displayMode:display})
    return display?'<span class="formula">'+markup+'</span>':markup
  } catch { return md.utils.escapeHtml(source) }
}
md.renderer.rules.math_inline=(tokens,i)=>formula(tokens[i].content,false)
md.renderer.rules.math_inline_double=md.renderer.rules.display_math=(tokens,i)=>formula(tokens[i].content,true)

const delimiters=[["\\[","\\]"],["$$","$$"],["[","]"]]
md.block.ruler.before("fence","display_math",(state,start,end,silent)=>{
  if(state.sCount[start]-state.blkIndent>=4)return false
  const line=n=>state.src.slice(state.bMarks[n]+state.tShift[n],state.eMarks[n]).trim()
  const first=line(start)
  const env=first.match(/^\\begin\{(align\*?|gather\*?|equation\*?|aligned|gathered|[pbvB]?matrix|cases)\}/)
  const pair=env?[env[0],"\\end{"+env[1]+"}"]:delimiters.find(([open])=>first.startsWith(open))
  if(!pair)return false
  const [open,close]=pair
  if(open==="[" && first!=="[")return false
  const parts=[]
  for(let n=start;n<Math.min(end,start+150);n++){
    const row=line(n)
    if(n>start && (/^(```|~~~)/.test(row) || row===open && open!==close))return false
    const value=n===start?row.slice(open.length):row
    const marker=value.indexOf(close)
    if(marker<0 || (open==="[" && row!=="]")){parts.push(value);continue}
    const tail=value.slice(marker+close.length).trim()
    if(tail && !/^[.,;:!?]$/.test(tail))return false
    parts.push(value.slice(0,marker))
    let content=parts.join("\n").trim()
    if(!content || (open==="[" && !/\\[a-zA-Z]+|[_^]=?\{/.test(content)))return false
    if(silent)return true
    if(env)content=open+content+close
    const token=state.push("display_math","math",0)
    token.block=true
    token.map=[start,n+1]
    token.content=content+tail
    state.line=n+1
    return true
  }
  return false
},{alt:["paragraph","reference","blockquote","list"]})

// Same-line displays may have surrounding words. Consume only the formula.
md.inline.ruler.before("escape","display_in_prose",(state,silent)=>{
  const start=state.pos
  if(!state.src.startsWith("\\[",start))return false
  const end=state.src.indexOf("\\]",start+2)
  if(end<0 || end>=state.posMax)return false
  if(!silent)state.push("display_math","math",0).content=state.src.slice(start+2,end)
  state.pos=end+2
  return true
})
const fence=md.renderer.rules.fence
md.renderer.rules.fence=(tokens,i,...args)=>{
 const t=tokens[i], lang=t.info.trim().toLowerCase()
 if(["math","latex","tex"].includes(lang)) return formula(t.content,true)
 return fence(tokens,i,...args)
}
const image=md.renderer.rules.image
md.renderer.rules.image=(tokens,i,...args)=>{
 const src=tokens[i].attrGet("src")
 if(/^data:image\/(png|gif|jpeg|webp);base64,/i.test(src))return image(tokens,i,...args)
 return '<a href="'+md.utils.escapeHtml(src)+'">▧ '+md.utils.escapeHtml(tokens[i].content||"Open image")+'</a>'
}
const root=document.querySelector("main")
const measure=()=>window.webkit?.messageHandlers?.layout?.postMessage(Math.ceil(root.getBoundingClientRect().height))
new ResizeObserver(measure).observe(root)
let count=0
window.draw=async(text,size,spacing,live)=>{
 root.style.fontSize=size+'px'
 root.style.lineHeight=(size*1.24+spacing)+'px'
 try { root.innerHTML=md.render(text) } catch {root.textContent=text}
 for(const table of root.querySelectorAll("table")) {
   const box=document.createElement("div");box.className="scroll";table.replaceWith(box);box.append(table)
 }
 measure()
 if(live || !window.mermaid)return
 mermaid.initialize({startOnLoad:false,theme:"dark",securityLevel:"strict",maxEdges:200,flowchart:{htmlLabels:false}})
 for(const code of root.querySelectorAll("code.language-mermaid")){
   if(code.textContent.length>20000 || /%%\{|^---/m.test(code.textContent)) continue
   try{
     const {svg}=await mermaid.render("diagram"+(++count),code.textContent)
     const box=document.createElement("div");box.className="scroll";box.innerHTML=svg
     code.parentElement.replaceWith(box)
   }catch{}
 }
 measure()
}
