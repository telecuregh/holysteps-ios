import foods from './usda.json'
export function barcode(raw){
 const s=raw.trim()
 if(!/^(?:\d{8}|\d{12,14})$/.test(s)||!Number(s))return ''
 const code=s.padStart(14,'0')
 return [...code].reduce((n,c,i)=>n+Number(c)*(i%2?1:3),0)%10?'':code
}
export function portion(food,g){
 if(!Number.isFinite(g)||g<=0||g>10000)throw Error('Check portion')
 return food.slice(2,6).map(n=>n===null?null:Number((n*g/100).toFixed(2)))
}
const words=text=>text.toLowerCase().match(/[a-z0-9]+/g)||[]
const match=(w,t)=>w===t||w===t+'s'
let searchIndex
export function findFood(query){
 const terms=words(query).filter(x=>x!=='of'&&x!=='and')
 if(!terms.length||terms[0].length<2||terms.length>12)return []
 searchIndex??=foods.map(food=>({food,tokens:words(food[0]),main:words(food[0].split(',')[0])}))
 const results=[]
 for(const {food,tokens,main} of searchIndex){
  // A substring such as "oats" in "groats" is not a valid ingredient.
  if(!terms.every(t=>tokens.some(w=>match(w,t))))continue
  let score=terms.filter(t=>main.some(w=>match(w,t))).length*10
  if(main.length===1&&terms.some(t=>match(main[0],t)))score+=6
  if(tokens.includes('meatless')&&!terms.includes('meatless'))score-=20
  if(tokens.includes('raw')||tokens.includes('cooked')||tokens.includes('steamed'))score++
  results.push({food,score})
 }
 return results.sort((a,b)=>b.score-a.score||a.food[0].length-b.food[0].length).slice(0,25).map(x=>x.food)
}
export async function product(code,load){
 if(!code||barcode(code)!==code)throw Error('Invalid barcode')
 const data=await load(Number(code)%256)
 const bytes=typeof data==='string'?Uint8Array.from(atob(data),c=>c.charCodeAt(0)):data
 const stream=new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'))
 return (await new Response(stream).json())[code]
}
export function block(buffer,n){
 const index=new DataView(buffer)
 let start=1024
 for(let i=0;i<n;i++)start+=index.getUint32(i*4)
 return new Uint8Array(buffer,start,index.getUint32(n*4))
}
