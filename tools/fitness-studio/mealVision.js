// MobileNetV2. CHW floats with per-channel int8 weights. No photo crosses a network or native bridge.
const classes='apple_pie baby_back_ribs baklava beef_carpaccio beef_tartare beet_salad beignets bibimbap bread_pudding breakfast_burrito bruschetta caesar_salad cannoli caprese_salad carrot_cake ceviche cheesecake cheese_plate chicken_curry chicken_quesadilla chicken_wings chocolate_cake chocolate_mousse churros clam_chowder club_sandwich crab_cakes creme_brulee croque_madame cup_cakes deviled_eggs donuts dumplings edamame eggs_benedict escargots falafel filet_mignon fish_and_chips foie_gras french_fries french_onion_soup french_toast fried_calamari fried_rice frozen_yogurt garlic_bread gnocchi greek_salad grilled_cheese_sandwich grilled_salmon guacamole gyoza hamburger hot_and_sour_soup hot_dog huevos_rancheros hummus ice_cream lasagna lobster_bisque lobster_roll_sandwich macaroni_and_cheese macarons miso_soup mussels nachos omelette onion_rings oysters pad_thai paella pancakes panna_cotta peking_duck pho pizza pork_chop poutine prime_rib pulled_pork_sandwich ramen ravioli red_velvet_cake risotto samosa sashimi scallops seaweed_salad shrimp_and_grits spaghetti_bolognese spaghetti_carbonara spring_rolls steak strawberry_shortcake sushi tacos takoyaki tiramisu tuna_tartare waffles'.split(' ')
export function license(data){
 if(data.byteLength!==2467884||new DataView(data).getUint32(0)!==0x48534631)throw Error('Unexpected food model')
 return new TextDecoder().decode(new Uint8Array(data,8,new DataView(data).getUint32(4,true)))
}
export async function infer(data,rgba,current=()=>true){
 license(data)
 if(rgba.length!==224*224*4)throw Error('Bad input dimensions')
 let offset=(11+new DataView(data).getUint32(4,true))&~3
 let size=224,channels=3,x=new Float32Array(3*224*224),last=Date.now()
 for(let c=0;c<3;c++){
  const mean=[.485,.456,.406][c],std=[.229,.224,.225][c]
  for(let j=0;j<50176;j++)x[c*50176+j]=(rgba[4*j+c]/255-mean)/std
 }
 const pause=async()=>{
  if(Date.now()-last>=15){await new Promise(resolve=>setTimeout(resolve,0));last=Date.now()}
  if(!current())throw Error('Cancelled')
 }
 async function conv(n,kernel,stride,depth,clip,skip){
  const width=size/stride,pixels=width*width,inputs=depth?1:channels
  const scales=new Float32Array(data,offset,n),bias=new Float32Array(data,offset+n*4,n)
  const weights=new Int8Array(data,offset+8*n,n*inputs*kernel*kernel)
  offset+=n*8+weights.length
  const y=new Float32Array(n*pixels)
  for(let f=0;f<n;f++){
   if((f&15)===0)await pause()
   const start=f*pixels
   if(kernel===1){
    for(let c=0;c<channels;c++){
     const w=weights[f*channels+c],src=c*pixels
     for(let j=0;j<pixels;j++)y[start+j]+=w*x[src+j]
    }
   }else{
    for(let c=0;c<inputs;c++)for(let dy=-1;dy<=1;dy++)for(let dx=-1;dx<=1;dx++){
     const w=weights[(f*inputs+c)*9+(dy+1)*3+dx+1]
     const source=(depth?f:c)*size*size
     for(let r=dy<0?1:0;r<width&&stride*r+dy<size;r++){
      const row=source+(stride*r+dy)*size+dx,dest=start+r*width
      for(let j=dx<0?1:0;j<width&&stride*j+dx<size;j++)y[dest+j]+=w*x[row+stride*j]
     }
    }
   }
   for(let j=start;j<start+pixels;j++){
    const value=y[j]*scales[f]+bias[f]
    y[j]=clip?Math.max(0,Math.min(6,value)):skip?value+skip[j]:value
   }
  }
  x=y;size=width;channels=n
 }
 await conv(32,3,2,false,true)
 for(const [n,count,step] of [[16,1,1],[24,2,2],[32,3,2],[64,4,2],[96,3,1],[160,3,2],[320,1,1]]){
  for(let j=0;j<count;j++){
   const stride=j?1:step,skip=stride===1&&n===channels?x:null
   if(n!==16)await conv(channels*6,1,1,false,true)
   await conv(channels,3,stride,true,true)
   await conv(n,1,1,false,false,skip)
  }
 }
 await conv(1280,1,1,false,true)
 const pooled=new Float32Array(1280)
 for(let i=0;i<x.length;i++)pooled[Math.floor(i/49)]+=x[i]/49
 x=pooled;size=1
 await conv(classes.length,1,1,false,false)
 if(offset!==data.byteLength||!x.every(Number.isFinite))throw Error('Invalid model')
 return x
}
export function candidates(scores){
 const peak=Math.max(...scores),total=Array.from(scores).reduce((n,v)=>n+Math.exp(v-peak),0)
 return classes.map((name,i)=>({name:name.replaceAll('_',' '),score:Math.exp(scores[i]-peak)/total}))
  .sort((a,b)=>b.score-a.score).slice(0,3).filter(x=>x.score>=.08).map(x=>x.name)
}
