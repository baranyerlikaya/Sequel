import MarkdownIt from "markdown-it"
import tex from "markdown-it-texmath"
import katex from "katex"
import hl from "highlight.js/lib/common"

const math={trust:false,throwOnError:false,strict:"ignore",output:"mathml",maxExpand:500,maxSize:20}
const md=new MarkdownIt({html:false,breaks:true,highlight:(code,lang)=>
  lang && hl.getLanguage(lang) && code.length<50000 ? hl.highlight(code,{language:lang,ignoreIllegals:true}).value : ""})
md.use(tex,{engine:katex,delimiters:["brackets","dollars"],katexOptions:math})
const fence=md.renderer.rules.fence
md.renderer.rules.fence=(tokens,i,...args)=>{
 const t=tokens[i], lang=t.info.trim().toLowerCase()
 if(["math","latex","tex"].includes(lang)) return '<div class="formula">'+katex.renderToString(t.content,{...math,displayMode:true})+'</div>'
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
