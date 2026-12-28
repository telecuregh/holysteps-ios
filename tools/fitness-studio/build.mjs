import {build} from 'esbuild'
import {readFileSync,writeFileSync} from 'node:fs'
import {fileURLToPath} from 'node:url'
import {resolve} from 'node:path'
const dir=fileURLToPath(new URL('.',import.meta.url))
const js=(await build({entryPoints:[resolve(dir,'studio.js')],bundle:true,format:'iife',globalName:'HolyStudio',target:['chrome85','safari16'],write:false,minify:true})).outputFiles[0].text
const html=`<!doctype html><html lang="en"><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data: blob:; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"><style>body{margin:0;background:#0e1b2a}${readFileSync(resolve(dir,'studio.css'),'utf8')}</style><main id="studio"></main><script>${js}
(()=>{
const host=JSON.parse(new TextDecoder().decode(Uint8Array.from(atob('__BOOT__'), c=>c.charCodeAt(0))))
function send(message){
 const json=JSON.stringify(message)
 if(window.webkit?.messageHandlers?.training) window.webkit.messageHandlers.training.postMessage(json)
 else window.Training.post(json)
}
let id=0
const pending=new Map()
window.trainingSaved=(n,ok)=>{pending.get(n)?.(ok);pending.delete(n)}
host.exchange=pair=>new Promise((resolve,reject)=>{
 const request=++id
 const timeout=setTimeout(()=>{pending.delete(request);reject(Error())},15000)
 pending.set(request,value=>{clearTimeout(timeout);try{resolve(JSON.parse(atob(value)))}catch{reject(Error())}})
 send({id:request,pair})
})
host.products=bucket=>new Promise((resolve,reject)=>{
 const request=++id
 const timeout=setTimeout(()=>{pending.delete(request);reject(Error())},10000)
 pending.set(request,value=>{clearTimeout(timeout);value?resolve(value):reject(Error())})
 send({id:request,bucket})
})
host.foodModel=async()=>{
 const data=new Uint8Array(2467884)
 for(let part=0;part<10;part++){
  const chunk=await new Promise((resolve,reject)=>{
   const request=++id
   const timeout=setTimeout(()=>{pending.delete(request);reject(Error())},8000)
   pending.set(request,value=>{clearTimeout(timeout);value?resolve(value):reject(Error())})
   send({id:request,part})
  })
  data.set(Uint8Array.from(atob(chunk),c=>c.charCodeAt(0)),part*262144)
 }
 return data.buffer
}
host.save=raw=>new Promise(resolve=>{pending.set(++id,resolve);send({id,raw})})
host.open=cmd=>send({cmd})
HolyStudio.mount(document.getElementById('studio'),host)
})()
</script></html>
`
if(html.split('__BOOT__').length!==2||html.split('</script>').length!==2)throw Error('Unsafe template')
for(const path of process.argv.slice(2))writeFileSync(path,html)
