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
export function findFood(query){
 const terms=query.toLowerCase().trim().split(/\s+/)
 if(terms[0].length<2)return []
 return foods.filter(([name])=>terms.every(t=>name.toLowerCase().includes(t))).sort((a,b)=>a[0].length-b[0].length).slice(0,25)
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
