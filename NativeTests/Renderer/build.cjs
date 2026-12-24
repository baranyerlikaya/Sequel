const fs=require('fs'),base='../../SequelNative/Assets.xcassets/'
const js=require('esbuild').buildSync({entryPoints:['render.js'],bundle:true,minify:true,write:false,legalComments:'inline',target:'safari18'}).outputFiles[0].text
for(const [name,content] of [['ChatRender',js],['ChatDiagram',fs.readFileSync('node_modules/mermaid/dist/mermaid.min.js','utf8')]]){
 const path=base+name+'.dataset/'
 fs.mkdirSync(path,{recursive:true})
 fs.writeFileSync(path+'bundle.txt',content)
 fs.writeFileSync(path+'Contents.json',JSON.stringify({data:[{filename:"bundle.txt",idiom:"universal"}],info:{author:"xcode",version:1}})+'\n')
}
fs.mkdirSync(base+"RenderNotices.dataset",{recursive:true})
let notices=''
for(const dir of Object.keys(require('./package-lock.json').packages)){
 if(!dir || !fs.existsSync(dir))continue
 for(const file of fs.readdirSync(dir).filter(n=>/^license(\.|$)/i.test(n))){
  notices+=dir+'\n'+fs.readFileSync(dir+'/'+file,'utf8')+'\n'
 }
}
fs.writeFileSync(base+'RenderNotices.dataset/notices.txt',notices)
fs.writeFileSync(base+'RenderNotices.dataset/Contents.json','{"data":[{"filename":"notices.txt","idiom":"universal"}],"info":{"author":"xcode","version":1}}\n')
const layout=base+"ChatPage.dataset/"
fs.mkdirSync(layout,{recursive:true})
fs.copyFileSync('page.html',layout+'page.txt')
fs.writeFileSync(layout+'Contents.json','{"data":[{"filename":"page.txt","idiom":"universal"}],"info":{"author":"xcode","version":1}}\n')
