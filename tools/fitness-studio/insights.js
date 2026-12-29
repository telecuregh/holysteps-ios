import {plus,validDay,kg,moves} from './model.js'

// Use reported observations, never fill a missing day with a score.
export function coach(s,today,hour,mode) {
 const week=s.history.filter(h=>h.date>=plus(today,-6)&&h.date<=today)
 const check=s.reflections?.find(c=>c.date===today)
 const last=week.filter(h=>h.date>=plus(today,-1))
 const easy=mode==='rest'||mode==='light'||check?.energy==='Low'||check?.sleep==='Restless'||last.some(h=>h.effort>=8||h.sets.some(x=>x.rpe>=8))
 const planned=s.plan.find(t=>t.date===today)
 const done=week.filter(h=>h.date===today)
 const message=mode==='rest'?'Today is a rest day. Your schedule can wait.':s.active?'Pick up where you paused.':done.length?
  'You logged '+done.reduce((n,x)=>n+x.minutes,0)+' minutes today. Take a moment to check how you feel.':
  easy?'Keep today flexible. Rest or choose an easier session if it feels right.':
  hour>=20?(s.plan.some(t=>t.date===plus(today,1))?'Wind down for the evening. You can preview tomorrow’s schedule.':'Wind down for the evening. Plan your next workout when you’re ready.'):
  planned?'On your schedule today · '+planned.title+' · '+planned.minutes+' min.':
  s.goal==='Stay active'?'A short walk counts toward your goal of staying active. Choose a session that fits your day.':
  'Today’s focus · '+s.goal+'. Choose a session that fits your time.'
 const reason=mode==='rest'||mode==='light'?'Based on your Body & energy check-in.':easy?(check?.energy==='Low'?'You reported low energy.':check?.sleep==='Restless'?'You reported restless sleep.':'You logged a hard effort today or yesterday.'):''
 return {message,reason,easy,done:done.length,planned}
}

export function progression(previous,prior,easy){
 if(!prior||!previous.includes(prior)||easy||previous.length<2||
  !previous.every(t=>t.rpe>0&&t.rpe<=7&&t.kg===prior.kg&&t.reps===prior.reps))return null
 if(prior.reps>=5&&prior.reps<12)return {...prior,reps:prior.reps+1}
 if(prior.reps===12&&prior.kg>=10&&prior.kg<500)return {...prior,kg:prior.kg+Math.min(2.5,Math.floor(prior.kg*.1)*.5),reps:10}
 return null
}

function csvRows(text){
 if(text.length>1000000)throw Error('Choose a smaller export.')
 const sep=text.split(/\r?\n/,1)[0].includes(';')?';':','
 let rows=[],r=[],v='',quote=false
 for(let i=0;i<text.length;i++){
  const c=text[i]
  if(c==='"'){
   if(quote&&text[i+1]==='"'){v+='"';i++}else quote=!quote
  }else if(!quote&&(c===sep||c==='\n'||c==='\r')){
   r.push(v.trim());v=''
   if(r.length>100)throw Error('Too many columns.')
   if(c!==sep){if(r.some(Boolean))rows.push(r);r=[]}
  }else v+=c
 }
 if(quote)throw Error('Incomplete export.')
 if(r.length||v.trim())rows.push([...r,v.trim()])
 return rows
}
function iso(v){
 const m=v.match(/^(\d{1,2}) ([A-Za-z]+) (\d{4})/)||v.match(/^([A-Za-z]+) (\d{1,2}), (\d{4})/)
 if(!m)return v.slice(0,10)
 const [,a,b,y]=m,month=isNaN(+a)?a:b
 const n='jan feb mar apr may jun jul aug sep oct nov dec'.split(' ').indexOf(month.slice(0,3).toLowerCase())+1
 return [y,String(n).padStart(2,'0'),(month===a?b:a).padStart(2,'0')].join('-')
}
function duration(v){
 if(/^\d+:\d\d:\d\d$/.test(v)){
  const [h,m,s]=v.split(':').map(Number)
  return h*60+m+s/60
 }
 const m=v.match(/^(?:(\d+)h\s*)?(?:(\d+)m\s*)?(?:(\d+)s)?$/)
 return m?(+m[1]||0)*60+(+m[2]||0)+(+m[3]||0)/60:0
}
export function importSessions(csv,history,today,unit='kg',distanceUnit='km'){
 const [headers,...rows]=csvRows(csv)
 const keys=headers?.map(x=>x.toLowerCase().replaceAll(' ','_'))||[]
 const garmin=keys.includes('activity_type')&&keys.includes('date')&&keys.includes('time')&&keys.includes('distance')&&keys.includes('title')
 const strava=keys.includes('activity_date')&&keys.includes('activity_id')
 const hevy=keys.includes('exercise_title')&&keys.includes('start_time')
 const strong=keys.includes('exercise_name')&&keys.includes('workout_name')
 if(!garmin&&!strava&&!hevy&&!strong)throw Error('Choose a Garmin Connect, Strava, Hevy or Strong workout CSV.')
 const found=new Map(),existing=new Set(history.map(x=>x.origin).filter(Boolean))
 let skipped=0
 for(const row of rows){
  const get=k=>row[keys.indexOf(k)]||''
  if(garmin){
   const stamp=get('date'),date=iso(stamp),title=get('title').slice(0,60),kind=get('activity_type').slice(0,30)
   const origin='garmin:'+stamp+'|'+kind,elapsed=duration(get('time').replace(/\.\d+$/,''))
   const km=Number(get('distance'))*(distanceUnit==='mi'?1.609344:1)
   if(!validDay(date)||date>today||stamp.length>55||!title||!kind||!get('distance')||!(elapsed>0&&elapsed<=1440&&km>=0&&km<=1500)||row.length!==keys.length||existing.has(origin)||found.has(origin)){skipped++;continue}
   found.set(origin,{origin,title,date,minutes:Math.max(1,Math.round(elapsed)),km,kind,sets:[],moves:[],effort:0})
   continue
  }
  const when=get(strava?'activity_date':hevy?'start_time':'date'),date=iso(when)
  const title=get(strava?'activity_name':hevy?'title':'workout_name').slice(0,60)
  const origin=strava?'strava:'+get('activity_id'):(hevy?'hevy:':'strong:')+when+'|'+title
  if(!validDay(date)||date>today||!title||when.length>55||existing.has(origin)||row.length!==keys.length){skipped++;continue}
  const elapsed=hevy?(Date.parse(get('end_time'))-Date.parse(when))/60000:strong?duration(get('duration')):Number(get('elapsed_time'))/60
  const minutes=Math.max(1,Math.round(elapsed))
  const km=strava?Number(get('distance'))*(distanceUnit==='mi'?1.609344:1):0
  if(!(elapsed>0&&minutes<=1440&&km>=0&&km<=1500)||strava&&!/^\d{1,24}$/.test(get('activity_id'))){skipped++;continue}
  const h=found.get(origin)||{origin,title,date,minutes,km,kind:strava?get('activity_type').slice(0,30)||'Activity':'Strength',effort:0,sets:[],moves:[]}
  if(!strava){
   const name=get(hevy?'exercise_title':'exercise_name').slice(0,70)
   const load=get(hevy?(keys.includes('weight_kg')?'weight_kg':'weight_lbs'):'weight')
   const value=kg(load,hevy?(keys.includes('weight_kg')?'kg':'lb'):unit),reps=Number(get('reps'))
   if(!name||!load||!(value>=0&&value<=2500&&Number.isInteger(reps)&&reps>=1&&reps<=1000)){skipped++;continue}
   if(!h.moves.includes(name))h.moves.push(name)
   const group=moves.find(m=>m[0].toLowerCase()===name.toLowerCase())?.[1]||'Other'
   h.sets.push({name,group,kg:value,reps,rpe:0})
  }
  found.set(origin,h)
 }
 return {sessions:[...found.values()].sort((a,b)=>b.date.localeCompare(a.date)),skipped}
}

// Keyboard dictation delivers text. Do not take an audio recording or infer a serving size.
export function mealQuantity(raw){
 const phrase=raw.trim().replace(/[.?!]$/,'').replace(/^(i (ate|had)|log)\s+/i,'')
 const match=phrase.match(/^(\d+(?:\.\d+)?)\s*(grams?|g|ounces?|oz)\s+(?:of\s+)?(.+)$/i)
 if(!match)return null
 const grams=+match[1]*(/^o/i.test(match[2])?28.349523125:1)
 return grams>=0.1&&grams<=10000?{grams:+grams.toFixed(1),query:match[3]}:null
}

// MyFitnessPal meal summaries. Missing nutrients are unknown. No notes or free text are retained.
export function nutritionRows(raw,menu,today){
 const [header,...rows]=csvRows(raw)
 const fields=header?.map(x=>x.toLowerCase().replace(/\s+\(g\)$/,''))||[]
 if(!['date','meal','calories'].every(x=>fields.includes(x)))throw Error('Use a nutrition CSV with Date, Meal and Calories columns.')
 const seen=new Set(menu.map(m=>m.source))
 const meals=[]
 for(const r of rows){
  if(r.length!==fields.length)continue
  const value=k=>r[fields.indexOf(k)]||''
  const date=value('date'),name=value('meal').slice(0,60)
  if(!validDay(date)||date>today||!name||/^(total|daily total)$/i.test(name))continue
  const source='mfp:'+date+':'+name.toLowerCase()
  const macros=['protein','carbohydrates','fat','calories'].map(k=>value(k)===''?null:Number(value(k)))
  if(seen.has(source)||macros[3]===null||macros.some(n=>n!==null&&(!Number.isFinite(n)||n<0||n>100000)))continue
  meals.push({source,date,name,macros})
  seen.add(source)
 }
 return {meals,skipped:rows.length-meals.length}
}

// Compare only actual check-ins, with separate denominators for missing days.
export function recoveryTrend(s,d){
 const stats=end=>{
  const rows=(s.reflections||[]).filter(x=>x.date>=plus(end,-6)&&x.date<=end)
  return {days:rows.length,low:rows.filter(x=>x.energy==='Low').length,restless:rows.filter(x=>x.sleep==='Restless').length}
 }
 const now=stats(d),before=stats(plus(d,-7))
 if(now.days<3||before.days<3)return []
 return [['Low energy','low'],['Restless sleep','restless']].map(([name,key])=>
  name+' · '+now[key]+'/'+now.days+' vs '+before[key]+'/'+before.days+' days')
}

export function raceWeeks(race,start){
 if(!validDay(race)||race<start)return 4
 return Math.min(24,1+Math.floor((Date.parse(race)-Date.parse(start))/604800000))
}

// Only split where the next food has its own explicit portion, so "rice and beans" stays together.
export function mealParts(raw){
 const parts=raw.split(/(?:\s*(?:,|\+)\s*|\s+(?:and|plus)\s+)(?=\d+(?:\.\d+)?\s*(?:grams?|g|ounces?|oz)\b)/i)
 if(parts.length>6)return []
 const items=parts.map(mealQuantity)
 return items.every(Boolean)?items:[]
}
