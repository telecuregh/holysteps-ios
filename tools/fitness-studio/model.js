// Calendar dates stay local. Session clocks are absolute so locking a phone cannot add time.
export const day=(d=new Date())=>[d.getFullYear(),String(d.getMonth()+1).padStart(2,'0'),String(d.getDate()).padStart(2,'0')].join('-')
export const at=s=>new Date(s+'T12:00:00')
export const plus=(s,n)=>{const d=at(s);d.setDate(d.getDate()+n);return day(d)}
export const weekday=s=>(at(s).getDay()+6)%7
export const monday=s=>plus(s,-weekday(s))
export const kg=(value,unit)=>Number(value)*(unit==='lb'?0.45359237:1)
export const weight=(value,unit)=>+(value/(unit==='lb'?0.45359237:1)).toFixed(2)
export const validDay=s=>typeof s==='string'&&/^\d{4}-\d\d-\d\d$/.test(s)&&day(at(s))===s
export const goalNames=['Strength','Stay active','Mobility','Walk to run','5K','10K','Half marathon','Marathon','Cycling']
export const days=['Mon','Tue','Wed','Thu','Fri','Sat','Sun']
export const groups=['Legs','Back','Chest','Shoulders','Arms','Core','Full body']
export const moves=[
 ['Squat','Legs','None'],['Chair squat','Legs','Chair'],['Step-up','Legs','Step'],['Glute bridge','Legs','None'],
 ['Wall push-up','Chest','Wall'],['Push-up','Chest','None'],['Floor press','Chest','Dumbbells'],
 ['Row','Back','Dumbbells'],['Band row','Back','Band'],['Reverse snow angel','Back','None'],
 ['Shoulder press','Shoulders','Dumbbells'],['Wall slide','Shoulders','Wall'],['Lateral raise','Shoulders','Dumbbells'],
 ['Curl','Arms','Dumbbells'],['Band curl','Arms','Band'],['Dead bug','Core','None'],['Bird dog','Core','None'],
 ['Bench press','Chest','Barbell'],['Barbell row','Back','Barbell'],['Deadlift','Full body','Barbell']
]
export const gear=['Chair','Wall','Mat','Step','Dumbbells','Band','Barbell','Treadmill','Bike']
export const fresh=()=>({v:1,goal:goalNames[1],days:[0,2,4],minutes:20,place:'Home',Home:[],Gym:[],unit:'kg',plan:[],history:[],avoid:[],templates:[],meals:[],menu:[],routes:[],target:3,rest:60})
export function read(raw){
 if(!raw)return fresh()
 const s=JSON.parse(raw)
 if(s.v!==1||!goalNames.includes(s.goal)||!['Gym','Home'].includes(s.place)||!['kg','lb'].includes(s.unit)||
 !['days','Home','Gym','plan','history','templates','avoid','meals','menu','routes'].every(k=>Array.isArray(s[k]))||
 !s.plan.every(t=>validDay(t.date)&&typeof t.title==='string')||
 !s.history.every(t=>validDay(t.date)&&Array.isArray(t.sets)&&Number.isFinite(t.minutes)&&t.sets.every(x=>Number.isFinite(x.kg)&&Number.isInteger(x.reps)))||
 !s.routes.every(r=>typeof r.title==='string'&&Array.isArray(r.points)&&r.points.length>=2&&r.points.length<=3000&&r.points.every(point=>Array.isArray(point)&&point.length===2&&point.every(Number.isFinite)&&Math.abs(point[0])<=90&&Math.abs(point[1])<=180))||
 !s.templates.every(t=>Array.isArray(t.moves))||!s.menu.every(t=>validDay(t.date))||
 !s.meals.every(t=>typeof t.name==='string'&&Array.isArray(t.macros)&&t.macros.every(n=>n===null||Number.isFinite(n)))||
 (s.undo&&!Array.isArray(s.undo))||
 (s.active&&(!Array.isArray(s.active.sets)||!Array.isArray(s.active.moves))))throw Error('Invalid training data')
 return {...fresh(),...s}
}
export function matches(r,s,time=s.minutes){
 if(r.minutes>time||r.minutes<1||s.avoid.includes(r.id))return false
 const equipment=r.equipment.toLowerCase()
 if(/optional|^none|^shoes|^good shoes/.test(equipment))return true
 if(equipment.includes('counter')||equipment.includes('pillow')||equipment.includes('hill')||equipment.includes('stair'))return false
 const needed=gear.filter(k=>equipment.includes(k.toLowerCase().replace(/s$/,'')))
 return needed.length>0&&needed.every(k=>s[s.place].includes(k))
}
export function schedule(s,library,today,weeks=4,mode){
 const result=[],activeDays=new Set(s.days)
 const choices=library.filter(r=>matches(r,s))
 const fav=s.goal==='Strength'?['STRENGTH','CORE']:s.goal==='Mobility'?['MOBILITY','YOGA','RESTORE']:['CARDIO','BALANCE','MOBILITY','STRENGTH']
 const recent=s.history.filter(h=>h.date>=plus(today,-3)&&h.date<=today)
 const light=mode==='light'||recent.some(h=>h.effort>=8||h.sets.some(t=>t.rpe>=8))||
  s.reflections?.some(r=>r.date===today&&(r.energy==='Low'||r.sleep==='Restless'))
 const candidates=choices.filter(r=>fav.includes(r.kind))
 const easy=choices.filter(r=>['MOBILITY','RESTORE'].includes(r.kind))
 for(let i=0;i<weeks*7;i++){
  const date=plus(today,i)
  if(i===0&&mode==='rest')continue
  if(!activeDays.has(weekday(date))||s.history.some(h=>h.date===date)||s.active?.date===date)continue
  const index=result.length
  if(['Walk to run','5K','10K','Half marathon','Marathon','Cycling'].includes(s.goal)){
   if(s.goal!=="Cycling"&&s.race&&date>s.race)continue
   const ride=s.goal==='Cycling',walk=s.goal==='Walk to run'
   const race=!ride&&s.race||null
   const event=race===date,close=race&&plus(date,6)>=race
   const week=Math.floor(i/7),previous=result.at(-1)
   const adjacent=previous?.date===plus(date,-1)||recent.some(h=>h.date===plus(date,-1))
   const logs=s.history.filter(h=>h.date>=plus(today,-27)&&h.date<=today&&/^(trail ?run|run|running)$/i.test(h.kind))
   const baseline=logs.length?Math.min(s.minutes,Math.max(...logs.map(h=>h.minutes))):Math.min(20,s.minutes)
   const lighter=(index===0&&light)||close||adjacent||week%4===3
   const build=logs.length>=3&&week>0&&!lighter
   const slot=ride?s.minutes:Math.min(s.minutes,Math.round(baseline*(build?1.05:1)))
   const minutes=lighter?Math.min(20,slot):slot
   const phase=event?'Event day':close?'Event week':lighter?'Recovery':build?'Practice':'Base'
   const title=ride?'Ride':event?s.goal+' · event day':walk?'Walk / run':s.goal+' · '+phase.toLowerCase()
   const reason=event?'Review your event plan. Log your actual time when done.':
    close?'Shorter option before your event. Rest if you prefer.':
    lighter?'Lighter option. Take a rest day or walk instead.':
    ride?'Fits your available time.':build?'Based on your recent runs. Stay within your time limit.':
    'Use a comfortable pace. Walking breaks are fine.'
   result.push({date,title,minutes,kind:ride?'Cycling':'Run',reason,
    ...(!ride?{race,phase,intervals:walk&&!event?{work:build?50:40,rest:build?70:80,rounds:Math.max(1,Math.floor(minutes/2))}:null}:{})})
  }else{
   const recovery=index===0&&light&&easy.length>0
   const list=recovery?easy:candidates
   if(!list.length)continue
   const r=list[index%list.length]
   result.push({date,title:r.title,minutes:r.minutes,id:r.id,kind:r.kind,reason:recovery?'Lighter option after a high effort entry.':'Fits your goal, available time and equipment.'})
  }
 }
 return result
}
export function realign(plan,today,days,blocked=[]){
 const occupied=new Set(blocked),out=[]
 let cursor=today
 if(!days.length)return null
 for(const task of [...plan].sort((a,b)=>a.date.localeCompare(b.date))){
  let date=task.date>cursor?task.date:cursor
  let count=0
  while(occupied.has(date)||!days.includes(weekday(date))){
   if(++count>366)return null
   date=plus(date,1)
  }
  if(task.race&&date>task.race)return null
  out.push({...task,date});occupied.add(date);cursor=plus(date,1)
 }
 return out
}
export function plates(load,bar,available){
 const sorted=[...new Set(available.filter(n=>n>0&&n<=100))].sort((a,b)=>b-a)
 if(load<bar||load>2000||bar<0||!sorted.length)return null
 let amount=Math.round((load-bar)*500)
 const result=[]
 for(const p of sorted){
  const size=Math.round(p*1000)
  if(size<1)continue
  const n=Math.floor(amount/size)
  if(n)result.push([p,n])
  amount-=n*size
 }
 return {result,remaining:amount/500}
}
export function trackDistance(points){
 const r=Math.PI/180
 let total=0
 for(let i=1;i<points.length;i++){
  const [a,b]=points[i-1],[c,d]=points[i]
  const h=Math.sin((c-a)*r/2)**2+Math.cos(a*r)*Math.cos(c*r)*Math.sin((d-b)*r/2)**2
  total+=12742*Math.asin(Math.sqrt(Math.min(1,h)))
 }
 return total
}
export function parseRoute(input){
 const fromGPX=[...input.matchAll(/<(?:\w+:)?(?:trkpt|rtept)\b([^>]{1,500})>/gi)]
 const list=fromGPX.length?fromGPX.map(m=>['lat','lon'].map(k=>Number(m[1].match(new RegExp('\\b'+k+'\\s*=\\s*["\\x27]([^"\\x27]+)'))?.[1]))):
 input.trim().split(/\n/).map(line=>line.split(',').map(x=>x.trim()?Number(x):NaN))
 if(list.length<2||list.length>3000||list.some(p=>p.length!==2||!p.every(Number.isFinite)||Math.abs(p[0])>90||Math.abs(p[1])>180))return null
 return list
}
export function summarize(history,from,to){
 const rows=history.filter(h=>h.date>=from&&h.date<=to)
 return {sessions:rows.length,minutes:rows.reduce((n,r)=>n+r.minutes,0),km:rows.reduce((n,r)=>n+(r.km||0),0),volume:rows.reduce((n,r)=>n+r.sets.reduce((v,t)=>v+t.kg*t.reps,0),0)}
}
export function finish(s,session){
 if(!s.active||session.key!==s.active.key||s.history.some(t=>t.key===session.key))return false
 s.history.unshift(session)
 s.plan=s.plan.filter(t=>t.date!==session.planned)
 delete s.undo;delete s.interval;delete s.active
 return true
}

// A saved launch alone is never evidence of completion. Only match the corresponding
// player result after this launch and consume it once, including after a restart.
export function reconcile(s,results){
 const p=s.guided
 if(!p)return false
 const log=results.find(x=>x.id===p.id&&validDay(x.date)&&x.t>=p.start&&x.t-p.start<86400000)
 if(!log||s.history.some(h=>h.key===log.t))return false
 s.history.unshift({key:log.t,date:log.date,kind:p.kind,title:p.title,minutes:p.minutes,km:0,sets:[],moves:[],effort:0,planned:p.planned,routine:p.id})
 s.plan=s.plan.filter(t=>!(t.date===p.planned&&t.id===p.id))
 delete s.guided
 delete s.undo
 return true
}

// Project onto local track segments. An offset is an estimate, not a walking direction.
export function routeProgress(points,[lat,lon]){
 const wrap=x=>((x+540)%360)-180
 const scale=Math.cos(lat*Math.PI/180)
 let total=0,best=Infinity,along=0,index=0,ambiguous=false
 const segments=[]
 for(let i=1;i<points.length;i++){
  const a=points[i-1],b=points[i],x=wrap(a[1]-lon)*scale,y=a[0]-lat
  const dx=wrap(b[1]-a[1])*scale,dy=b[0]-a[0],span=dx*dx+dy*dy
  const t=span?Math.min(1,Math.max(0,-(x*dx+y*dy)/span)):0
  const d=111.195*Math.hypot(x+t*dx,y+t*dy),km=trackDistance([a,b])
  if(d<best){best=d;along=total+t*km;index=i}
  segments.push([d,total+t*km])
  total+=km
 }
 ambiguous=segments.some(([d,s])=>d<best+.03&&Math.abs(s-along)>.15)
 return {offset:best,remaining:total-along,index,ambiguous}
}

// Geometry along the imported line only. Avoid directions at ambiguous crossings.
export function cues(points){
 const directions=['N','NE','E','SE','S','SW','W','NW']
 let km=0,last=null,lastKm=0
 const result=[]
 for(let i=1;i<points.length;i++){
  const a=points[i-1],b=points[i],distance=trackDistance([a,b])
  if(distance<=0)continue
  const angle=Math.atan2(((b[1]-a[1]+540)%360-180)*Math.cos(a[0]*Math.PI/180),b[0]-a[0])*180/Math.PI
  const delta=(angle-last+540)%360-180
  if(last===null||(Math.abs(delta)>=42&&km-lastKm>=.025)){
   result.push({km,label:(last===null?'Start':Math.abs(delta)>150?'Reverse direction':delta>0?'Bend right':'Bend left')+' · '+directions[(Math.round(angle/45)+8)%8]})
   last=angle;lastKm=km
  }
  km+=distance
 }
 result.push({km,label:'Finish'})
 return result
}
export function nextCue(sheet,progress,accuracy=0){
 if(progress.ambiguous||progress.offset>.1||!Number.isFinite(accuracy)||accuracy>50)return 'Position uncertain. Check the map.'
 const at=sheet[sheet.length-1].km-progress.remaining
 if(progress.remaining<.015&&progress.offset<.015)return 'Near the finish'
 const next=sheet.find(c=>c.km>at+.005)||sheet[sheet.length-1]
 return next.label+' in '+Math.round(1000*(next.km-at))+' m along the outline'
}
