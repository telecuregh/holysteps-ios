import {infer,candidates,license} from './mealVision.js'
import {raceWeeks,recoveryTrend,coach,progression,importSessions,mealParts,nutritionRows} from './insights.js'
import {barcode,portion,findFood,product} from './food.js'
import {at,day,plus,weekday,monday,validDay,kg,weight,goalNames,days,groups,moves,gear,read,matches,schedule,realign,plates,trackDistance,cues,nextCue,routeProgress,parseRoute,summarize,finish,reconcile} from './model.js'

// All personal text is rendered as text nodes. No third-party code, direct storage or direct network requests.
export function mount(root,host){
 root.classList.add('hs-training')
 let s
 try{s=read(host.raw)}catch{root.textContent='Training history could not be read. Your saved copy has been left untouched.';return}
 const library=host.library,paid=host.paid
 let foodWeights
 let page=s.active?'Session':'Today',filter='All',period=7,preview=null,notice='',last=host.raw||'',timer,alive=true,pending=Promise.resolve(),rev=0
 const el=(tag,...children)=>{const e=document.createElement(tag);e.append(...children.filter(x=>x!==null&&x!==undefined&&x!==false));return e}
 const cls=(name,node)=>{node.className=name;return node}
 const row=(...a)=>cls('ft-row',el('div',...a)),title=t=>el('h3',t),big=t=>el('h2',t),small=t=>el('small',t),text=t=>el('p',t),kicker=t=>cls('kicker',small(t))
 const btn=(t,fn,c='')=>{const b=cls(c,el('button',t));b.type='button';b.onclick=fn;return b}
 const main=(t,fn)=>btn(t,fn,'primary')
 const card=(...nodes)=>el('section',...nodes)
 const add=(...nodes)=>root.append(...nodes.filter(Boolean))
 const output=el('output');output.setAttribute('role','status')
 const say=t=>{output.textContent=t}
 const field=(name,v='',type='text',max=300)=>{const n=el(type==='area'?'textarea':'input');if(type!=='area')n.type=type;n.value=v;n.maxLength=max;if(type==='number'){n.min='0';n.step='any';n.inputMode='decimal'}return {n,box:el('label',name,n),val:()=>n.value.trim(),num:()=>Number(n.value)}}
 const select=(name,values,v,fn)=>{const n=el('select');values.forEach(x=>n.add(new Option(x,x)));n.value=v;if(fn)n.onchange=()=>fn(n.value);return {n,box:el('label',name,n),val:()=>n.value}}
 const toggle=(a,x)=>{const i=a.indexOf(x);if(i<0)a.push(x);else a.splice(i,1)}
 const readiness=()=>host.readinessDay===day()?host.readiness:null
 const today=()=>day(),date=d=>at(d).toLocaleDateString(undefined,{weekday:'short',month:'short',day:'numeric'})
 const fmt=n=>Number(n.toFixed(2)).toLocaleString()
 function commit(message='',repaint=true){
  const raw=JSON.stringify(s)
  if(new TextEncoder().encode(raw).length>380000){s=read(last);render();say('Training storage is full. Remove an unused route or recipe to make room.');return}
  const id=++rev
  pending=pending.then(async()=>{
   try{
    if(!alive)return
    if(!await host.save(raw))throw Error()
    last=raw
    if(id===rev&&s.club)clubUpdate()
    if(id===rev&&s.pair&&lastCount!==summarize(s.history,monday(today()),today()).sessions)exchange()
    if(id===rev&&message)say(message)
   }catch{if(id===rev&&alive){s=read(last);render();say('Unable to save. The last saved copy was restored.')}}
  })
  if(repaint)render()
 }
 const go=p=>{page=p;preview=null;render();root.scrollIntoView({block:'start'})}
 const upgrade=t=>btn(t+' · Fitness',()=>host.open('plans'))
 const eligible=()=>library.filter(r=>matches(r,s))
 const totals=(n=7)=>summarize(s.history,plus(today(),1-n),today())
 const progress=(value,max)=>{const p=el('progress');p.max=max;p.value=Math.min(value,max);p.setAttribute('aria-label',value+' of '+max);return p}
 const countLabel=(n,label)=>n+' '+label+(n===1?'':'s')
 const summary=t=>countLabel(t.sessions,'session')+' · '+t.minutes+' min · '+fmt(t.km)+' km'
 function openRoutine(r,t){
  if(s.active)return say('Finish your active workout before starting another.')
  if(!library.some(x=>x.id===r.id))return say('Open the workout library to choose an available session.')
  const planned=t||s.plan.find(x=>x.id===r.id&&x.date===today())
  const launch={id:r.id,title:r.title,kind:r.kind,minutes:r.minutes,planned:planned?.date,start:Date.now()}
  s.guided=launch
  commit('',false)
  pending.then(()=>{if(alive&&s.guided===launch)host.open('routine:'+r.id)})
 }
 function changePlan(list){
  if(s.active)return say('Finish your session before changing the schedule.')
  if(readiness()==='rest'&&list?.some(t=>t.date===today()))return say('Keep today free. Preview your plan again from Plan.')
  if(!list?.length)return say('No sessions fit. Try a different duration, day or equipment choice.')
  preview=list;render()
 }
 function planPreview(){
  if(!preview||s.active)return
  add(cls('ft-hero',card(kicker('Preview • '+countLabel(preview.length,'session')),title('Your next sessions'),
   ...preview.slice(0,7).map(t=>text(date(t.date)+' · '+t.title+' · '+t.minutes+' min')),
   preview.length>7?el('details',el('summary','Later sessions'),...preview.slice(7).map(t=>text(date(t.date)+' · '+t.title+' · '+t.minutes+' min'))):null,
   small('Replaces future and missed sessions. Completed workouts stay in History.'),
   row(btn('Cancel',()=>{preview=null;render()}),paid?main('Use this plan',()=>{s.undo=s.plan;s.plan=preview;preview=null;page='Today';commit('Plan saved')}):upgrade('Save adaptive plan')))))
 }
 function repeat(t){
  const routine=library.find(r=>r.id===t.routine)
  if(routine)openRoutine(routine)
  else start(t)
 }
 function start(t){
  if(s.active){go('Session');say('Finish or discard this session first.');return}
  const planned=s.plan.find(x=>x===t)
  delete s.interval
  s.active={key:Date.now(),intervals:t.intervals,date:today(),title:t.title,kind:t.kind||'Strength',minutes:t.minutes||s.minutes,planned:planned?.date,sets:[],moves:[...t.moves||[]],effort:0,km:0,started:Date.now()}
  page='Session';commit()
 }
 function planCard(t){
  const r=library.find(x=>x.id===t.id),dest=field('Move to',t.date,'date')
  const controls=el('details',el('summary','Move or change session'),dest.box,btn('Move session',()=>{
   if(s.active)return say('Finish the active workout first.');if(!validDay(dest.val())||dest.val()<today()||s.plan.some(p=>p!==t&&p.date===dest.val())||s.history.some(h=>h.date===dest.val()))return say('Choose an open day from today onward.')
   if(t.race&&(dest.val()>t.race||t.phase==='Event day'))return say('Change the event date in Plan and preview a new schedule.')
   s.undo=structured(s.plan);t.date=dest.val();s.plan.sort((a,b)=>a.date.localeCompare(b.date));commit('Session moved')
  }),...eligible().filter(x=>x.id!==t.id).map(x=>btn('Swap for '+x.title+' · '+x.minutes+' min',()=>{if(s.active)return say('Finish your active workout first.');s.undo=structured(s.plan);delete t.intervals;delete t.race;delete t.phase;Object.assign(t,{id:x.id,title:x.title,minutes:x.minutes,kind:x.kind,reason:'Your choice'});commit()})))
  return card(kicker((t.date<today()?'Missed · ':'')+date(t.date)),title(t.title+' · '+t.minutes+' min'),small(t.reason||'Use your own pace.'),r?main('Open guided workout',()=>openRoutine(r,t)):null,btn('Track this session',()=>start(t)),controls)
 }
 const structured=x=>JSON.parse(JSON.stringify(x))
 function recovery(){
  const d=today(),rows=s.reflections||[],current=rows.find(x=>x.date===d)
  const energy=select('Energy',['Choose','Low','Steady','High'],current?.energy||'Choose')
  const sleep=select('Sleep',['Choose','Restless','Fair','Restful'],current?.sleep||'Choose')
  const week=rows.filter(x=>x.date>=plus(d,-6)&&x.date<=d)
  const recent=totals(),prior=summarize(s.history,plus(d,-13),plus(d,-7))
  const hint=el('small')
  hint.setAttribute('role','status')
  hint.hidden=true
  function checkChoices(){
   const missing=[energy,sleep].filter(x=>x.val()==='Choose')
   hint.hidden=missing.length===0
   hint.textContent=missing.length===2?'Choose your energy level and how you slept.':missing.length===1?(missing[0]===energy?'Choose your energy level.':'Choose how you slept.'):''
   return !missing.length
  }
  energy.n.onchange=sleep.n.onchange=()=>{if(!hint.hidden)checkChoices()}
  add(card(kicker('Daily check-in'),title('How ready do you feel?'),row(energy.box,sleep.box),hint,
   main(current?'Update today':'Save for today',()=>{
    if(!checkChoices())return
    s.reflections=[{date:d,energy:energy.val(),sleep:sleep.val()},...rows.filter(x=>x.date!==d&&x.date>=plus(d,-89))]
    commit('Check-in saved')
   }),current?btn('Remove today',()=>{s.reflections=rows.filter(x=>x!==current);commit()}):null))
  const advice=coach(s,d,new Date().getHours(),readiness())
  add(card(kicker('Recovery · based on your log'),title(current?current.energy+' energy · '+current.sleep.toLowerCase()+' sleep':'No check-in yet'),
   text(advice.reason||advice.message),small('Last seven days · '+week.length+' check-ins'),
   ...recoveryTrend(s,d).map(text),
   recoveryTrend(s,d).length?small('Last 7 days vs the previous 7. Only days you logged count.'):null,
   ...week.slice().sort((a,b)=>b.date.localeCompare(a.date)).map(x=>text(date(x.date)+' · '+x.energy+' energy · '+x.sleep.toLowerCase()+' sleep')),
   text('Training · '+recent.minutes+' min over the last 7 days'),
   small(prior.sessions?'Previous 7 days · '+prior.minutes+' min':'No sessions logged in the previous 7 days'),
   btn('Back to today',()=>go('Today'))))
 }
 function importPanel(){
  const file=field('Workout export','','file'),previewBox=el('div')
  file.n.accept='.csv,text/csv'
  const reset=()=>{file.n.value='';previewBox.replaceChildren()}
  const mass=select('Strong weights',['kg','lb'],s.unit,reset),distance=select('Garmin / Strava distance',['km','mi'],'km',reset)
  file.n.onchange=async()=>{
   const f=file.n.files?.[0]
   previewBox.replaceChildren()
   if(!f)return
   if(f.size>1000000)return say('Choose a CSV under 1 MB.')
   try{
    const raw=await f.text()
    if(!alive||!file.n.isConnected||f!==file.n.files[0])return
    const {sessions,skipped}=importSessions(raw,s.history,today(),mass.val(),distance.val())
    const message=countLabel(sessions.length,'workout')+' · '+skipped+' duplicate or unsupported rows skipped'
    if(!sessions.length)return previewBox.replaceChildren(message)
    const sample=sessions.slice(0,10).map(h=>text(h.date+' · '+h.title+' · '+h.minutes+' min · '+(h.sets.length?h.sets.length+' sets':fmt(h.km)+' km')))
    previewBox.replaceChildren(title(message),...sample,small('Check the units. Importing adds these workouts to your history and weekly counts.'),main('Import '+countLabel(sessions.length,'workout'),()=>{
     const first=Math.min(0,...s.history.map(h=>h.key).filter(Number.isSafeInteger))-1
     sessions.forEach((h,n)=>h.key=first-n)
     const next=[...s.history,...sessions].sort((a,b)=>b.date.localeCompare(a.date))
     if(new TextEncoder().encode(JSON.stringify({...s,history:next})).length>340000)return say('Choose fewer rows so there is space for new sessions.')
     s.history=next;filter='All';commit('Workouts imported')
    }),btn('Cancel',reset))
   }catch(e){previewBox.replaceChildren(e.message||'Could not read the export.')}
  }
  return el('details',el('summary','Bring your workout history'),small('Garmin Connect, Hevy, Strong or Strava activities.csv · up to 1 MB. Choose units before opening the file. Original files stay on your device.'),
   row(mass.box,distance.box),file.box,previewBox)
 }
 function importNutrition(){
  const file=field('MyFitnessPal nutrition CSV','','file'),box=el('div')
  file.n.accept='.csv,text/csv'
  file.n.onchange=async()=>{
   box.replaceChildren()
   const f=file.n.files?.[0]
   if(!f)return
   if(f.size>1000000)return say('Choose a CSV under 1 MB.')
   try{
    const raw=await f.text()
    if(!alive||!file.n.isConnected||file.n.files[0]!==f)return
    const {meals,skipped}=nutritionRows(raw,s.menu,today())
    if(!meals.length)return box.replaceChildren('No new meals found. Check the date format and column names.')
    box.replaceChildren(title(meals.length+' meals · '+skipped+' rows skipped'),
     ...meals.slice(0,6).map(m=>text(m.date+' · '+m.name+' · '+m.macros[3]+' kcal')),
     btn('Add to daily logs',()=>{
      const menu=[...s.menu,...meals.map(m=>({...m,id:m.source}))]
      if(new TextEncoder().encode(JSON.stringify({...s,menu})).length>340000)return say('Select a smaller date range.')
      s.menu=menu;commit('Meal history imported')
     }),btn('Cancel',()=>{file.n.value='';box.replaceChildren()}))
   }catch(e){box.replaceChildren(e.message)}
  }
  return el('details',el('summary','Import meal history'),small('One summary per date and meal. Use YYYY-MM-DD dates. Existing imports are skipped.'),file.box,box)
 }
 function quickMeal(){
  const label=field('Meal description','','text',120),picker=field('Add a meal photo','','file'),previewBox=el('div')
  picker.n.accept='image/jpeg,image/png,image/webp'
  const recognition=el('div')
  recognition.setAttribute('role','status')
  let photo='',loading=false
  picker.n.onchange=async()=>{
   const f=picker.n.files?.[0]
   previewBox.replaceChildren();recognition.replaceChildren();photo='';loading=false;label.n.oninput()
   if(!f)return
   if(f.size>15000000)return say('Choose a smaller photo.')
   loading=true
   const img=new Image()
   try{
    img.src=await new Promise((resolve,reject)=>{
     const reader=new FileReader()
     reader.onload=()=>resolve(reader.result)
     reader.onerror=reject
     reader.readAsDataURL(f)
    })
    await img.decode()
    if(!alive||!picker.n.isConnected||f!==picker.n.files[0])return
    const canvas=el('canvas'),scale=Math.min(1,196/Math.max(img.width,img.height))
    canvas.width=Math.max(1,Math.round(img.width*scale));canvas.height=Math.max(1,Math.round(img.height*scale))
    canvas.getContext('2d').drawImage(img,0,0,canvas.width,canvas.height)
    photo=canvas.toDataURL('image/jpeg',.65)
    previewBox.replaceChildren(cls('meal-preview',canvas))
    const current=()=>alive&&picker.n.isConnected&&f===picker.n.files[0]
    if(!current())return
    recognition.replaceChildren(small('Looking for a match on this device…'))
    const crop=el('canvas'),side=Math.min(img.width,img.height)*.875
    crop.width=crop.height=224
    const ctx=crop.getContext('2d')
    ctx.drawImage(img,(img.width-side)/2,(img.height-side)/2,side,side,0,0,224,224)
    const pixels=ctx.getImageData(0,0,224,224).data
    loading=false
    try{
     foodWeights??=host.foodModel()
     const data=await foodWeights
     if(!current())return
     const hits=candidates(await infer(data,pixels,current))
     if(!current())return
     const grams=field('Portion in grams (optional)','','number')
     recognition.replaceChildren(small(hits.length?'Possible matches · choose only if correct':'No clear match. Describe the meal instead.'),
      hits.length?grams.box:null,...hits.map(name=>btn(name,()=>{
       if(grams.val()&&(!Number.isFinite(grams.num())||grams.num()<.1||grams.num()>10000))return say('Check the portion in grams.')
       label.n.value=(grams.val()?grams.val()+' g ':'')+name
       label.n.oninput()
       if(grams.val())matchFood.click()
       label.n.focus()
      })),el('details',el('summary','About photo suggestions'),small('Recognizes 101 dish types. It cannot determine ingredients, allergens or portion sizes.'),text(license(data))))
    }catch{
     if(current()){foodWeights=undefined;recognition.replaceChildren(small('Photo suggestions unavailable. Type a description or use dictation.'))}
    }
   }catch{say('Choose a JPEG or PNG photo.')}
   finally{if(f===picker.n.files[0])loading=false}
  }
  const photos=s.mealNotes||[],suggestions=el('div')
  let selected=null
  label.n.oninput=()=>{selected=null;suggestions.replaceChildren()}
  const matchFood=btn('Find nutrition values',()=>{
   const parts=mealParts(label.val())
   selected=null
   if(!parts.length)return suggestions.replaceChildren('Give each food a weight, for example “100 grams of banana and 50 grams of oats”.')
   const choices=[],clear=()=>{selected=null;suggestions.replaceChildren()}
   function choose(i){
    if(i===parts.length){
     selected=choices
     suggestions.replaceChildren(...selected.map(x=>el('div',text(x.name),small(x.items),small(x.macros.map((n,j)=>['Protein','Carbs','Fat','Energy'][j]+' '+(n===null?'unknown':fmt(n)+(j===3?' kcal':' g'))).join(' · ')))),btn('Clear match',clear))
     return
    }
    const part=parts[i],hits=findFood(part.query)
    const heading=small((i+1)+' of '+parts.length+' · '+part.grams+' g · '+part.query)
    if(!hits.length)return suggestions.replaceChildren(heading,text('No match. Edit the description or save a note without nutrition values.'),btn('Clear match',clear))
    suggestions.replaceChildren(heading,small('Choose the matching USDA food.'),...hits.slice(0,6).map(food=>btn(food[0],()=>{
     choices.push({name:food[0],items:part.grams+' g · USDA FDC '+food[1],macros:portion(food,part.grams)})
     choose(i+1)
    })),btn('Clear match',clear))
   }
   choose(0)
  })
  return card(title('Quick meal log'),small('Type or use your keyboard microphone to dictate. Try “100 grams of banana and 50 grams of oats”. Photo suggestions run on this device. Only small previews are saved.'),
   picker.box,previewBox,recognition,label.box,matchFood,suggestions,main('Log meal',()=>{
    if(loading)return say('Wait for the photo preview.')
    if(!selected&&suggestions.childElementCount)return say('Finish matching each food or clear the match to save a note.')
    if(!photo&&!label.val())return say('Choose a photo or describe your meal.')
    const entries=[{date:today(),name:label.val()||'Meal',photo},...photos]
    if(JSON.stringify(entries).length>100000||new TextEncoder().encode(JSON.stringify({...s,mealNotes:entries})).length>340000)return say('Remove an older photo or save a text entry instead.')
    const base=Date.now()
    for(const [index,item] of (selected??[]).entries()){
     const existing=s.meals.find(m=>m.items===item.items&&m.name===item.name)
     const recipe=existing||{...item,id:'meal-'+base+'-'+index,code:''}
     if(!existing)s.meals.unshift(recipe)
     s.menu.push({date:today(),id:recipe.id})
    }
    s.mealNotes=entries;commit(selected?'Meal and nutrition logged':'Meal logged')
   }),photos.length?el('details',el('summary','Meal journal · '+photos.length),small('Removing a note leaves nutrition entries in your daily log.'),...photos.map(entry=>{
    const image=el('img')
    if(entry.photo?.startsWith('data:image/jpeg;base64,')){image.src=entry.photo;image.alt=entry.name}
    return card(small(entry.date),text(entry.name),entry.photo?image:null,btn('Remove entry',()=>{s.mealNotes=photos.filter(x=>x!==entry);commit()}))
   })):null)
 }

 function dashboard(){
  const hour=new Date().getHours(),advice=coach(s,today(),hour,readiness())
  const next=advice.planned,missed=s.plan.filter(x=>x.date<today()).length
  const greeting=host.name?'Hi, '+host.name.split(' ')[0]:'Your training'
  const action=readiness()==='rest'?main('Review recovery',()=>go('Recovery')):s.active?main('Resume '+s.active.title,()=>go('Session')):
   advice.done?main('View history',()=>go('History')):
   advice.easy?main('Review recovery',()=>go('Recovery')):
   hour>=20?main(s.plan.length?'View schedule':'Plan my week',()=>go('Plan')):
   advice.planned?main('Start '+next.title,()=>next.id&&library.some(r=>r.id===next.id)?openRoutine(library.find(r=>r.id===next.id),next):start(next)):
   main('Plan my week',()=>go('Plan'))
  add(cls('ft-hero',card(kicker('Daily coach · '+date(today())),big(greeting),text(advice.message),
   advice.reason?small(advice.reason):null,action,
   row(btn('Recovery',()=>go('Recovery')),btn('Log workout',()=>go('Session'))))))
  if(missed)add(card(title(missed+' missed session'+(missed===1?'':'s')),text('Keep your current dates or preview a new schedule.'),paid?btn('Preview new dates',()=>changePlan(realign(s.plan,today(),s.days,[...s.history.map(x=>x.date),s.active?.date]))):small('Move any session below for free.')))
  if(doneToday())add(btn('After training · Meal ideas',()=>go('Meals')))
  planPreview()
  if(s.undo&&!s.active)add(btn('Undo schedule change',()=>{s.plan=s.undo;delete s.undo;commit()}))
  const weekStart=monday(today()),end=plus(weekStart,6)
  const done=s.history.filter(h=>h.date>=weekStart&&h.date<=end)
  const scheduled=s.plan.filter(t=>t.date>=weekStart&&t.date<=end)
  const completed=done.filter(h=>h.planned>=weekStart&&h.planned<=end).length
  if(done.length||scheduled.length)add(card(title('This week'),text(completed+' of '+countLabel(scheduled.length+completed,'scheduled session')+' completed · '+countLabel(done.length,'total workout')),...done.map(h=>small(date(h.date)+' · '+h.title+' ✓'))))
  const visible=s.plan.filter(t=>t.date===today())
  if(readiness()!=='rest')visible.forEach(t=>add(planCard(t)))
  else if(visible.length)add(el('details',el('summary','Review today’s schedule'),...visible.map(planCard)))
  const rest=s.plan.filter(t=>t.date!==today())
  if(rest.length)add(el('details',el('summary','Other sessions · '+rest.length),...rest.map(planCard)))
  if(readiness()!=='rest'&&!s.plan.length)add(card(title('Ready when you are'),text('Find a guided workout or build a session from your own exercises.'),row(btn('Workouts',()=>go('Library')),btn('Strength log',()=>go('Session')))))
  add(s.active||readiness()==='rest'?null:btn('Start interval timer',()=>go('Intervals')))
 }
 function plan(){
  const pick=(label,list,key)=>select(label,list,s[key],v=>{s[key]=v;preview=null;commit()}).box
  const min=select('Minutes per session',['10','15','20','30','45','60'],String(s.minutes),v=>{s.minutes=Number(v);preview=null;commit()})
  const chooser=(arr,options,labels=options)=>row(...options.map((x,i)=>btn(labels[i],()=>{toggle(arr,x);preview=null;commit()},arr.includes(x)?'chosen':'')))
  const target=field('Event date (optional)',s.race||'','date')
  const running=['5K','10K','Half marathon','Marathon','Walk to run'].includes(s.goal)
  const span=running&&s.race?raceWeeks(s.race,today()):4
  target.n.onchange=()=>{s.race=target.val();preview=null;commit()}
  add(card(kicker('Weekly planner'),title('What are you working toward?'),pick('Goal',goalNames,'goal'),['5K','10K','Half marathon','Marathon','Walk to run'].includes(s.goal)?target.box:null,
   row(min.box,pick('Equipment profile',['Home','Gym'],'place')),small('Available days'),chooser(s.days,[0,1,2,3,4,5,6],days),
   small('Equipment available at '+s.place.toLowerCase()+' • leave empty for no equipment'),chooser(s[s.place],gear),
   small('Choose a goal and preview your schedule. Running and cycling entries are time slots you pace yourself.'),
   running&&s.race&&!s.days.includes(weekday(s.race))?small('Event falls outside your training days. Select '+days[weekday(s.race)]+' to include it.'):null,
   running&&s.race&&plus(today(),167)<s.race?small('Showing the first 24 weeks. Refresh later to include your event.'):null,
   main('Preview '+(paid&&span>1?(span===4?'four':span)+' weeks':'one week'),()=>{
    if(s.goal==="Cycling"&&!s[s.place].includes("Bike"))return say('Select Bike under available equipment to plan a ride.')
    if(s.race&&['5K','10K','Half marathon','Marathon','Walk to run'].includes(s.goal)&&(!validDay(s.race)||s.race<today()))return say('Choose an upcoming date.')
    if(!s.days.length)return say('Choose at least one day.')
    changePlan(schedule(s,library,today(),paid?span:1,readiness()))
   })))
  planPreview()
  const distance={'5K':5,'10K':10,'Half marathon':21.0975,'Marathon':42.195}[s.goal]
  if(distance){
   const runs=s.history.filter(h=>/^(run|running|trail run|trailrun)$/i.test(h.kind)&&h.minutes>0&&h.km>0&&h.date>=plus(today(),-27)&&h.date<=today())
   const recent=summarize(runs,plus(today(),-27),today())
   const pace=recent.km?Math.round(60*recent.minutes/recent.km):0
   const seconds=field('Seconds per km',pace%60,'number'),minutes=field('Minutes per km',pace?Math.floor(pace/60):'','number')
   const estimate=el('div')
   const format=t=>[Math.floor(t/3600),Math.floor(t/60)%60,t%60].map(x=>String(x).padStart(2,'0')).join(':')
   const update=()=>{
    const value=minutes.num()*60+seconds.num()
    if(!minutes.val()||!Number.isInteger(minutes.num())||!Number.isInteger(seconds.num())||seconds.num()<0||seconds.num()>=60||value<60||value>3600)return estimate.replaceChildren('Enter a pace from 1 to 60 minutes per km.')
    const points=[1,5,10,15,20,25,30,35,40].filter(km=>km<distance)
    estimate.replaceChildren(title('Finish at this pace · '+format(Math.round(distance*value))),...points.map(km=>small(km+' km · '+format(km*value))))
   }
   minutes.n.oninput=seconds.n.oninput=update;update()
   add(card(kicker('Even splits · '+s.goal),title('Plan your pace'),small(pace?'Based on '+runs.length+' logged runs in the last 28 days. Adjust the pace to compare finish times.':'Choose a pace to see split times. These are estimates at a constant pace.'),row(minutes.box,seconds.box),estimate))
  }
  const activity=select('Activity',kinds,'Strength'),when=field('Date',today(),'date'),what=field('Activity name','','text',55)
  add(card(title('Schedule one workout'),activity.box,what.box,when.box,btn('Add to calendar',()=>{
   if(!what.val()||!validDay(when.val())||when.val()<today()||s.history.some(h=>h.date===when.val())||s.plan.some(t=>t.date===when.val()))return say('Enter a name and an open date.')
   s.undo=structured(s.plan);s.plan.push({date:when.val(),title:what.val(),kind:activity.val(),minutes:s.minutes});s.plan.sort((a,b)=>a.date.localeCompare(b.date));page='Today';commit()
  })))
 }
 function browse(){
  const search=field('Search exercises or equipment','','search'),list=el('div')
  const selectKind=select('Activity',['All',...new Set(library.map(r=>r.kind))],'All')
  const time=select('Up to (min)',['Any','5','10','15','20','30','45','60'],'Any')
  const style=select('Focus',['All','Getting started','Low impact','Seated','No equipment'],'All')
  const focus=r=>{
   if(style.val()==='Getting started')return ['gentle_yoga','easy_walk','mobility_reset','restorative_stretch'].includes(r.id)
   if(style.val()==='Low impact')return ['gentle_yoga','easy_walk','mobility_reset','restorative_stretch','heart_walk','pilates_core'].includes(r.id)
   if(style.val()==='Seated')return /seated|sitting/i.test(r.title+' '+r.summary)
   if(style.val()==='No equipment')return /^(none|optional)/i.test(r.equipment)
   return true
  }
  const impact=select('Effort',['All','Gentle','Higher energy'],'All')
  const show=()=>{
   const rows=library.filter(r=>focus(r)&&(time.val()==='Any'||r.minutes<=+time.val())&&(filter==='All'||(filter==='10 min'?r.minutes<=10:matches(r,s)))&&(selectKind.val()==='All'||r.kind===selectKind.val())&&(impact.val()==='All'||(impact.val()==='Gentle'?r.gentle:!r.gentle))&&[r.title,r.equipment,r.summary].join(' ').toLowerCase().includes(search.val().toLowerCase()))
   list.replaceChildren(small(rows.length?countLabel(rows.length,'guided workout'):'No matches. Try All or another duration.'),...rows.map(r=>card(kicker(r.kind+' · '+r.minutes+' min'),title(r.title),text(r.summary),small(r.equipment),main('Start guided session',()=>openRoutine(r)),btn(s.avoid.includes(r.id)?'Allow in my plan':'Exclude from future plans',()=>{toggle(s.avoid,r.id);commit('Preference saved',false);show()}))))
  }
  time.n.onchange=show;style.n.onchange=show;search.n.oninput=show;selectKind.n.onchange=show;impact.n.onchange=show
  const shortcuts=['All','10 min','My equipment'].map(x=>btn(x,()=>{filter=x;markSelected();show()}))
  function markSelected(){
   for(const button of shortcuts){
    const selected=filter===button.textContent
    button.classList.toggle('chosen',selected)
    button.setAttribute('aria-pressed',String(selected))
   }
  }
  markSelected()
  add(card(title('Guided workouts'),search.box,row(selectKind.box,impact.box),row(time.box,style.box),row(...shortcuts)),list)
  show()
 }
 const kinds=['Strength','Walk','Run','Cycling','Mobility','Other']
 const unit=()=>select('Weight unit',['kg','lb'],s.unit,u=>{s.unit=u;commit()}).box
 const showSet=t=>t.reps+' × '+weight(t.kg,s.unit)+' '+s.unit+(t.rpe?' · effort '+t.rpe+'/10':'')
 function clock(seconds){return Math.floor(seconds/60)+':'+String(seconds%60).padStart(2,'0')}
 function session(){
  const a=s.active
  if(!a){
   const name=field('Session name (optional)','','text',55),kind=select('Activity',kinds,'Strength')
   add(card(title('Start a session'),kind.box,name.box,main('Start logging',()=>start({title:name.val()||kind.val(),kind:kind.val()})),btn('Run / walk intervals',()=>go('Intervals'))))
   if(s.history.length)add(card(kicker('Most recent'),title(s.history[0].title),small(summary(totals())),btn('Repeat last session',()=>repeat(s.history[0]))))
   s.templates.forEach((t,i)=>add(card(title(t.title),small(t.moves.join(' · ')),row(btn('Start',()=>start(t)),btn('Remove template',()=>{s.templates.splice(i,1);commit()})))))
   add(btn('Plate calculator',()=>go('Plates')))
   return
  }
  const elapsed=cls('clock',text('')),count=cls('clock',text(''))
  let announced=a.until&&a.until<Date.now()
  const cue=typeof speechSynthesis==='undefined'?null:btn(s.cues?'Mute timer':'Enable voice cue',()=>{s.cues=!s.cues;commit()})
  const tick=()=>{
   if(!root.isConnected){clearInterval(timer);return}
   elapsed.textContent=clock(Math.max(0,Math.floor((Date.now()-a.started)/1000)))
   const left=Math.max(0,Math.ceil(((a.until||0)-Date.now())/1000))
   if(left)announced=false
   if(!left&&a.until&&!announced){
    announced=true
    if(s.cues&&cue)speechSynthesis.speak(new SpeechSynthesisUtterance((a.phase||'Rest')+' finished'))
   }
   count.textContent=left?(a.phase||'Rest')+' '+clock(left):a.until?(a.phase||'Rest')+' finished':''
  }
  timer=setInterval(tick,500)
  const rest=select('Rest after each set',['0','30','45','60','90','120','180'],String(s.rest),v=>{s.rest=Number(v);commit('',false)})
  add(cls('ft-hero',card(kicker('In progress'),big(a.title),elapsed,count,row(btn('Warm-up',()=>phase(180,'Warm-up')),btn('Cool down',()=>phase(180,'Cool down'))),row(rest.box,unit()),cue,row(btn('Add 15 seconds',()=>{a.until=Math.max(a.until||0,Date.now())+15000;commit('',false)}),btn('Skip rest',()=>{delete a.until;commit('',false)})))))
  function phase(sec,label){a.until=Date.now()+sec*1000;a.phase=label;commit(label+' timer started')}
  if(a.kind==='Run')add(card(title(a.intervals?'Your walk / run intervals':'Run timer'),small(a.intervals?a.intervals.rounds+' rounds · '+a.intervals.work+' s run / '+a.intervals.rest+' s walk':'Set your own rounds and cues.'),btn('Open interval timer',()=>go('Intervals'))))
  if(paid&&a.moves.length)add(select('Next set targets',['Suggest only','Fill automatically'],s.autoTargets?'Fill automatically':'Suggest only',v=>{s.autoTargets=v==='Fill automatically';commit()}).box)
  function exercise(name,i){
   const sets=a.sets.filter(t=>t.name===name),previous=s.history.filter(h=>h.date<a.date).sort((x,y)=>y.date.localeCompare(x.date)).find(h=>h.sets.some(t=>t.name===name))?.sets.filter(t=>t.name===name)||[]
   const prior=previous[sets.length]||sets[sets.length-1]||previous[previous.length-1]
   const suggested=paid&&a.date===today()&&sets.length<previous.length&&!a.sets.some(t=>t.rpe>=8)&&progression(previous,prior,coach(s,today(),12,readiness()).easy)
   const target=s.autoTargets&&suggested?suggested:prior
   const reps=field('Reps',target?.reps||'','number'),load=field(s.unit,target?weight(target.kg,s.unit):0,'number'),effort=field('Effort 1–10','','number')
   const group=moves.find(m=>m[0]===name)?.[1]||'Full body'
   const alt=moves.filter(([n,g,k])=>g===group&&n!==name&&!a.moves.includes(n)&&(k==='None'||s[s.place].includes(k)))
   const swap=select('Swap exercise',['Choose replacement',...alt.map(m=>m[0])],'Choose replacement',v=>{
    if(v==='Choose replacement')return
    if(sets.length)a.moves.push(v);else a.moves[i]=v
    commit()
   })
   return card(kicker(group),title(name),previous.length?small('Last time · '+previous.map(showSet).join(' / ')):small('First entry for this exercise'),
    suggested&&s.autoTargets?small('Target adjusted from your last session. Change it before logging if needed.'):suggested?btn('Use next target · '+showSet({...suggested,rpe:0}),()=>{
     reps.n.value=suggested.reps;load.n.value=weight(suggested.kg,s.unit)
    }):paid&&prior?.rpe?small(prior.rpe>=8?'Your last set felt hard. Consider an easier option today.':'Use the previous set as a starting point. Adjust it to how you feel.'):null,
    ...sets.map((t,j)=>row(small((j+1)+'. '+showSet(t)),btn('Undo set',()=>{a.sets.splice(a.sets.indexOf(t),1);delete a.until;commit()}))),
    row(reps.box,load.box,effort.box),main('Log set',()=>{
     if(!Number.isInteger(reps.num())||reps.num()<1||reps.num()>1000||load.num()<0||load.num()>2500||effort.num()<0||effort.num()>10||!load.val())return say('Enter reps and weight. Use zero for bodyweight.')
     a.sets.push({name,group,reps:reps.num(),kg:prior&&load.num()===weight(prior.kg,s.unit)?prior.kg:kg(load.num(),s.unit),rpe:effort.num()})
     delete a.phase
     if(s.rest)a.until=Date.now()+s.rest*1000
     commit('Set saved')
    }),alt.length?swap.box:null,!sets.length?btn('Remove exercise',()=>{a.moves.splice(i,1);commit()}):null)
  }
  a.moves.forEach((m,i)=>add(exercise(m,i)))
  const custom=field('Custom exercise','','text',48)
  const addMove=n=>{if(!n||a.moves.includes(n))return say('Choose a new exercise.');a.moves.push(n);commit()}
  const available=moves.filter(([n,g,k])=>!a.moves.includes(n)&&(k==='None'||s[s.place].includes(k)))
  const choose=select('Exercises · '+s.place,['Choose exercise',...available.map(m=>m[0])],'Choose exercise',v=>{if(v!=='Choose exercise')addMove(v)})
  add(card(title('Exercise log'),choose.box,row(custom.box,btn('Add exercise',()=>addMove(custom.val()))),btn('Plate calculator',()=>go('Plates')),
   a.moves.length?(paid?btn('Save routine',()=>{s.templates=s.templates.filter(t=>t.title!==a.title);s.templates.unshift({title:a.title,moves:a.moves.slice(),kind:a.kind,minutes:a.minutes});commit('Saved to your routines')}):upgrade('Save custom routines')):null))
  const duration=field('Minutes',a.actual||Math.max(1,Math.round((Date.now()-a.started)/60000)),'number')
  const dist=field('Distance (km)',a.km||0,'number'),effort=field('Overall effort 1–10',a.effort||'','number')
  const when=field('Completed on',a.date,'date')
  when.n.onchange=()=>{if(validDay(when.val())&&when.val()<=today()){a.date=when.val();commit('',false)}}
  duration.n.onchange=()=>{a.actual=duration.num();commit('',false)}
  dist.n.onchange=()=>{a.km=dist.num();commit('',false)}
  effort.n.onchange=()=>{a.effort=effort.num();commit('',false)}
  add(card(title('Finish session'),small('Use this log for sessions you have not recorded elsewhere.'),when.box,row(duration.box,dist.box,effort.box),
   main('Save workout',()=>{
    if(!validDay(when.val())||when.val()>today()||duration.num()<=0||duration.num()>1440||dist.num()<0||dist.num()>1500||effort.num()<0||effort.num()>10)return say('Check the date, duration, distance and effort.')
    const minutes=a.actual||Math.max(1,Math.round((Date.now()-a.started)/60000))
    if(finish(s,{key:a.key,date:when.val(),kind:a.kind,title:a.title,minutes,km:dist.num(),moves:a.moves,sets:a.sets,effort:effort.num(),planned:a.planned})){
     filter='All';page='History';commit('Workout saved')
    }
   }),el('details',el('summary','Discard session'),btn('Discard unsaved workout',()=>{delete s.interval;delete s.active;commit()}))))
 }
 function calculator(){
  const load=field('Target ('+s.unit+')','','number'),bar=field('Bar ('+s.unit+')',s.unit==='kg'?20:45,'number'),sizes=field('Plate sizes, separated by commas',s.unit==='kg'?'25,20,15,10,5,2.5,1.25':'45,35,25,10,5,2.5')
  const result=text('')
  add(card(title('Plate calculator'),unit(),row(load.box,bar.box),sizes.box,main('Calculate per side',()=>{
   const p=plates(load.num(),bar.num(),sizes.val().split(',').map(Number))
   result.textContent=p?'Each side: '+(p.result.map(([w,n])=>n+' × '+w+' '+s.unit).join(' + ')||'no plates')+(p.remaining?' · '+p.remaining+' '+s.unit+' short of target':''):'Check weight and plate sizes.'
  }),result,btn('Back to session',()=>go('Session'))))
 }
 function intervals(){
  const x=s.interval
  if(!x){
   const preset=s.active?.intervals
   const work=field('Run seconds',preset?.work||60,'number'),rest=field('Walk seconds',preset?.rest||90,'number'),rounds=field('Rounds',preset?.rounds||5,'number')
   const voice=select('Cues',typeof speechSynthesis==='undefined'?['Text']:['Text','Voice'],'Text')
   add(card(title('Interval timer'),small('Choose your own intervals. Keep this screen open for cues.'),row(work.box,rest.box,rounds.box),voice.box,main('Begin intervals',()=>{
    if(![work,rest,rounds].every(v=>Number.isInteger(v.num())&&v.num()>0&&v.num()<=3600)||rounds.num()>100)return say('Enter positive seconds and 1–100 rounds.')
    if(!s.active)s.active={key:Date.now(),date:today(),title:'Walk / run',kind:'Run',minutes:Math.ceil((work.num()+rest.num())*rounds.num()/60),sets:[],moves:[],km:0,effort:0,started:Date.now()}
    s.interval={session:s.active.key,work:work.num(),rest:rest.num(),rounds:rounds.num(),voice:voice.val()==='Voice',start:Date.now()};commit()
   })))
   return
  }
  const label=big(''),remaining=cls('clock',text('')),total=x.rounds*(x.work+x.rest)
  let spoken=''
  function update(){
   const seconds=Math.max(0,Math.floor(((x.pause||Date.now())-x.start)/1000)),pos=seconds%(x.work+x.rest),done=seconds>=total
   const cue=done?'Finished':pos<x.work?'Run':'Walk'
   label.textContent=done?cue:cue+' · '+(1+Math.floor(seconds/(x.work+x.rest)))+' of '+x.rounds
   remaining.textContent=done?'0:00':clock((pos<x.work?x.work:x.work+x.rest)-pos)
   if(!x.pause&&x.voice&&cue!==spoken&&typeof speechSynthesis!=='undefined'){speechSynthesis.speak(new SpeechSynthesisUtterance(cue));spoken=cue}
   if(done){clearInterval(timer);again.disabled=true}
  }
  const again=btn(x.pause?'Resume':'Pause',()=>{if(x.pause){x.start+=Date.now()-x.pause;delete x.pause}else x.pause=Date.now();commit()})
  add(card(label,remaining,again,btn('End timer',()=>{if(s.active?.kind==='Run'&&x.session===s.active.key)s.active.actual=Math.min(1440,Math.max(1,Math.round(Math.min(total,((x.pause||Date.now())-x.start)/1000)/60)))
   delete s.interval;page='Session';commit('Timer ended. Log your session when ready.')})))
  timer=setInterval(()=>root.isConnected?update():clearInterval(timer),500);update()
 }
 function history(){
  add(importPanel())
  const selected=select('Activity',['All',...new Set(s.history.map(h=>h.kind))],filter,v=>{filter=v;render()})
  const records=s.history.filter(h=>filter==='All'||filter===h.kind)
  const start=plus(today(),1-period),current=summarize(records,start,today()),previous=summarize(records,plus(start,-period),plus(start,-1))
  const volume=t=>fmt(weight(t.volume,s.unit))+' '+s.unit+' lifted'
  add(card(title('Training history'),small('Sessions in this training log only.'),selected.box,row(...[7,28,90].map(n=>btn(n+' days',()=>{period=n;render()},n===period?'chosen':''))),big(countLabel(current.sessions,'session')),text(current.minutes+' min · '+fmt(current.km)+' km'),small(volume(current)),
   paid?text('Previous '+period+' days · '+summary(previous)+' · '+volume(previous)):upgrade('Compare periods')))
  const recent=records.filter(h=>h.date>=start&&h.date<=today())
  if(paid){
   const sets=recent.flatMap(h=>h.sets)
   const counts=groups.map(g=>[g,sets.filter(t=>t.group===g).length]).filter(x=>x[1])
   if(counts.length)add(card(title('Sets by muscle group'),...counts.map(([g,n])=>el('div',small(g+' · '+n),progress(n,sets.length)))))
  }
  if(!recent.length)add(card(title('No sessions in this period'),btn('Log a session',()=>go('Session'))))
  for(const h of recent.sort((a,b)=>b.date.localeCompare(a.date))){
   const last=s.history.find(t=>t.key<h.key&&t.title===h.title)
   const minutes=field('Duration in minutes',h.minutes,'number'),distance=field('Distance in km',h.km,'number')
   add(card(kicker(date(h.date)+' · '+h.kind),title(h.title),small(h.minutes+' minutes · '+fmt(h.km)+' km'+(h.effort?' · effort '+h.effort+'/10':'')),
    ...h.sets.map(t=>text(t.name+' · '+showSet(t))),last?small('Previous session · '+last.minutes+' min · '+last.sets.length+' sets'):null,
    btn('Repeat workout',()=>repeat(h)),el('details',el('summary','Edit entry'),row(minutes.box,distance.box),btn('Update',()=>{
     if(minutes.num()<=0||minutes.num()>1440||distance.num()<0||distance.num()>1500)return say('Check minutes and distance.')
     h.minutes=minutes.num();h.km=distance.num();commit()
    }),btn('Remove from log',()=>{s.history=s.history.filter(t=>t.key!==h.key);commit('Removed')}))))
  }
 }
 let busy=false,partnerStatus='',lastCount=-1
 async function exchange(op='sync',invite=''){
  if(!host.exchange||busy||!alive)return
  const week=monday(today()),pair=s.pair
  if(op==='sync'&&pair?.week!==week)return
  const count=summarize(s.history,week,today()).sessions
  busy=true
  try{
   const reply=await host.exchange({op,key:invite||pair?.key||'',week,count})
   if(!alive||week!==monday(today())||s.pair!==pair)return
   if(op==='leave'||reply.expired&&op==='sync'){
    delete s.pair;lastCount=-1;commit(op==='leave'?'Sharing stopped':'Challenge ended. Start a new one to reconnect.');return
   }
   if(reply.expired||!('partner' in reply))throw Error()
   lastCount=count
   if(op!=='sync'){
    if(!/^[\w-]{32}$/.test(reply.key))throw Error()
    s.pair={week,key:reply.key,invite:reply.invite}
    commit()
   }
   partnerStatus=reply.partner===null?'Waiting for your partner':'Partner · '+reply.partner+' workouts this week'
   if(reply.partner!==null&&s.pair.invite){delete s.pair.invite;commit()}
  }catch{
   partnerStatus='Could not update. Check your connection or invitation.'
   if(page==='Challenge')say(partnerStatus)
  }finally{
   busy=false
   const status=root.querySelector('[data-partner]')
   if(status)status.textContent=partnerStatus
  }
 }
 function pairing(week){
  if(!host.exchange)return
  if(s.pair?.week===week){
   const status=small(partnerStatus||'Updating…');status.dataset.partner='yes'
   add(card(title('Together this week'),status,s.pair.invite?el('label','Send this single-use invitation privately',el('code',s.pair.invite)):null,
    btn('Refresh',()=>exchange()),btn('End challenge',()=>exchange('leave'))))
   exchange()
  }else{
   const code=field('Invitation code','','text',32)
   code.n.autocapitalize='none';code.n.spellcheck=false
   add(card(title('Connect with a friend'),small('Share only your weekly workout count with one friend until Sunday. Counts update when My training is open. The temporary connection ends if the server restarts.'),
    main('Create invitation',()=>exchange('create')),code.box,btn('Join and share count',()=>exchange('join',code.val()))))
  }
 }
 let clubBusy=false,clubPanel=null
 async function clubUpdate(action='sync',invite=''){
  const week=monday(today()),before=s.club
  if(!alive||!host.exchange||clubBusy||(!paid&&action!=='leave'))return
  if(['sync','leave'].includes(action)!==(before?.week===week))return
  clubBusy=true
  try{
   const count=summarize(s.history,week,today()).sessions
   const reply=await host.exchange({op:'club-'+action,key:invite||before?.key||'',week,count})
   if(!alive||before!==s.club||week!==monday(today()))return
   if(reply.closed||reply.expired&&before?.week===week){
    delete s.club;commit(reply.closed?'Club sharing stopped':'Club expired');return
   }
   if(!/^[\w-]{32}$/.test(reply.key)||!Array.isArray(reply.scores))throw Error()
   if(action!=='sync'){
    s.club={week,key:reply.key,number:reply.number}
    commit('Club connected')
   }
   if(page!=='Challenge'||!clubPanel)return
   clubPanel.replaceChildren(title('Weekly standings'),small('Updated '+new Date().toLocaleTimeString()+' · ties share a rank'),
    ...reply.scores.map(x=>text('#'+(1+reply.scores.filter(y=>y.count>x.count).length)+' · '+(x.number===reply.number?'You':'Member '+x.number)+' · '+x.count+' workouts')),
    ...reply.invite?[small('Send this single-use code privately. Refresh for another after someone joins.'),el('code',reply.invite)]:[])
  }catch{if(page==='Challenge')say('Club unavailable. Check your invitation or try again.')}
  finally{clubBusy=false}
 }
 function clubs(week){
  if(!host.exchange)return
  const joined=s.club?.week===week
  if(!paid&&!joined)return add(upgrade('Private clubs'))
  const code=field('Club invitation','','text',32)
  code.n.autocapitalize='none';code.n.spellcheck=false
  clubPanel=el('div')
  add(card(kicker('Private club · up to 10 people'),title('Most workouts this week'),
   small('Members see your number and weekly session count, including imported workouts. Only counts and random codes sync while training is open. Ends Sunday or on a server restart.'),
   ...(joined?[clubPanel,btn('Refresh standings',()=>clubUpdate()),btn(s.club.number===1?'Close club for everyone':'Leave club',()=>clubUpdate('leave'))]:
    [main('Create club and share count',()=>clubUpdate('create')),code.box,btn('Join club and share count',()=>{
     if(!/^[\w-]{32}$/.test(code.val()))return say('Check the club invitation.')
     clubUpdate('join',code.val())
    })])))
  if(joined)clubUpdate()
 }
 function together(){
  const start=monday(today()),n=summarize(s.history,start,today()).sessions
  const target=select('Weekly sessions',[1,2,3,4,5,6,7].map(String),String(s.target),v=>{s.target=Number(v);commit()})
  const message='Join me for '+s.target+' workouts this week in HolySteps! I’ve logged '+n+' so far.'
  clubs(start)
  pairing(start)
  if(host.exchange)return add(card(target.box,progress(n,s.target),text(n+' of '+s.target+' sessions')))
  const buddy=field('Partner’s shared count',s.partner?.week===start?s.partner.count:0,'number')
  add(card(kicker('Private challenge · '+date(start)),title('A week together'),target.box,progress(n,s.target),text(n+' of '+s.target+' sessions'),small('Share this message with a friend. Only the count and target are included.'),text(message),
   navigator.share?btn('Share invitation',async()=>{try{await navigator.share({text:message})}catch{say('Nothing shared.')}}):small('Select and copy the message above.'),
   buddy.box,btn('Save partner count',()=>{if(!Number.isInteger(buddy.num())||buddy.num()<0||buddy.num()>100)return say('Check the number of sessions.');s.partner={week:start,count:buddy.num()};commit('Saved for this week')}),small('Counts are entered manually. No contacts or routes are shared.')))
 }
 const doneToday=()=>s.history.some(h=>h.date===today())
 function mealIdeas(){
  const recipes=[
   ['Before','Banana and toast','Banana\nWhole grain bread','Toast the bread and top with sliced banana.'],
   ['Before','Fruit and yogurt','Berries\nPlain yogurt','Combine the fruit with yogurt or a suitable alternative.'],
   ['After','Rice and bean bowl','Rice\nCooked beans\nTomato\nAvocado','Combine hot cooked rice and beans. Top with chopped tomato and avocado.'],
   ['After','Chicken and sweet potato','Cooked chicken\nSweet potato\nGreens','Serve cooked chicken with baked sweet potato and greens.'],
   ['After','Tofu vegetable bowl','Tofu\nBrown rice\nMixed vegetables','Sauté tofu with vegetables and serve over cooked rice.'],
   ['Anytime','Chickpea salad','Cooked chickpeas\nCucumber\nTomato\nOlive oil\nLemon','Toss chopped vegetables and chickpeas with lemon and oil.']
  ]
  const moment=select('Meal ideas',['Before','After','Anytime'],doneToday()?'After':'Before')
  const content=el('div')
  function showIdeas(){
   const timing=moment.val()
   content.replaceChildren(text(timing==='Before'?'If you’re hungry, pick a familiar light snack before training.':timing==='After'?'Pair a carbohydrate with protein after your workout.':'Try a simple meal with vegetables and a protein source.'),
    small('Keep water handy. Check ingredients for allergies and your own dietary needs.'),
    ...recipes.filter(([when])=>when===timing).map(([,name,items,method])=>el('details',el('summary',name),text(items.split('\n').join(' · ')),small(method),
      btn('Save to my recipes',()=>{
       if(s.meals.some(x=>x.name===name))return say('Already in your recipes.')
       s.meals.unshift({id:Date.now(),name,items,code:'',macros:[null,null,null,null]})
       commit('Recipe saved. Add a serving to include it in your menu.')
      }))))
  }
  moment.n.onchange=showIdeas;showIdeas()
  return card(kicker('Training and food'),moment.box,content)
 }
 function catalogue(){
  const query=field('Food name or package barcode','','search',80),results=el('div')
  let seq=0
  function choose(food,code=''){
   ++seq
   const grams=field('Serving in grams',String(food[7]||100),'number'),preview=text('')
   const label=[food[6],food[0]].filter(Boolean).join(' · ')
   const save=main('Save this serving',()=>{
    if(save.disabled)return
    save.disabled=true
    s.meals.unshift({id:Date.now(),name:label.slice(0,160),items:grams.val()+' g · USDA FDC '+food[1],macros:portion(food,grams.num()),code})
    commit('Serving saved. Tap Add one serving to log it.')
   })
   function update(){
    try{
     const values=portion(food,grams.num())
     preview.textContent=values.map((v,i)=>['Protein','Carbs','Fat','Energy'][i]+' '+(v===null?'unknown':fmt(v)+(i===3?' kcal':' g'))).join(' · ')
     save.disabled=false
    }catch{save.disabled=true;preview.textContent='Enter a serving above zero, up to 10,000 g.'}
   }
   grams.n.oninput=update
   update()
   results.replaceChildren(title(label),small('USDA FoodData Central · '+food[1]+(food[8]?' · '+food[8]:'')+' · Check against your package.'),grams.box,preview,save)
  }
  async function lookup(){
   const id=++seq,q=query.val()
   if(/^\d+$/.test(q)){
    const code=barcode(q)
    if(!code)return results.replaceChildren('Check the barcode digits.')
    results.replaceChildren('Opening food labels…')
    try{
     const food=await product(code,host.products)
     if(id!==seq)return
     if(food)choose(food,q)
     else results.replaceChildren('No match. Enter the package values below.')
    }catch{if(id===seq)results.replaceChildren('Labels unavailable. Try again or enter the package values below.')}
   }else{
    const hits=findFood(q)
    results.replaceChildren(...(hits.length?hits.map(f=>btn(f[0],()=>choose(f))):['Try a food name such as brown rice.']))
   }
  }
  const scanned=value=>{if(alive&&query.n.isConnected){query.n.value=value;lookup()}}
  let scan=null
  if(!host.browser){
   window.foodScanned=scanned
   scan=btn('Scan barcode',()=>host.open('scanFood'))
  }else if(typeof BarcodeDetector!=='undefined'){
   const file=field('Scan barcode','','file')
   file.n.accept='image/*'
   file.n.setAttribute('capture','environment')
   file.n.onchange=async()=>{
    let image
    try{
     if(!file.n.files?.length)return
     image=await createImageBitmap(file.n.files[0])
     const codes=await new BarcodeDetector().detect(image)
     const match=codes.find(c=>['ean_8','ean_13','upc_a'].includes(c.format)&&barcode(c.rawValue))
     if(!match)throw Error()
     scanned(match.rawValue)
    }catch{results.replaceChildren('Could not read that barcode. Type the digits instead.')}
    finally{image?.close();file.n.value=''}
   }
   scan=file.box
  }
  query.n.oninput=()=>{++seq;results.replaceChildren()}
  query.n.onkeydown=e=>{if(e.key==='Enter'){e.preventDefault();lookup()}}
  return card(kicker('USDA FoodData Central'),title('Find a food'),query.box,small(host.browser?'First barcode search downloads 19 MB of labels. Searches stay on this device.':'Search offline by name or barcode.'),btn('Search foods',lookup),scan,results)
 }
 function meals(){
  add(quickMeal(),importNutrition())
  add(catalogue())
  add(mealIdeas())
  const name=field('Food or recipe','','text',60),items=field('Ingredients, one per line','','area',600)
  const code=field('Product barcode (optional)','','text',24),search=field('Find a saved name or barcode','','search',60)
  const macros=['Protein (g)','Carbs (g)','Fat (g)','Energy (kcal)'].map(label=>field(label,'','number'))
  const dateInput=field('Meal date',today(),'date')
  const list=el('div')
  const show=()=>{
   const q=search.val().toLowerCase()
   const matches=s.meals.filter(m=>m.name.toLowerCase().includes(q)||(m.code&&m.code===q))
   list.replaceChildren(...matches.map(m=>card(title(m.name),small(m.items),small(m.macros.map((v,i)=>v===null?'':macros[i].box.textContent+' '+v).filter(Boolean).join(' · ')),
    row(btn('Add one serving',()=>{
     if(!validDay(dateInput.val()))return say('Choose a date.')
     if(dateInput.val()>today()&&!paid)return host.open('plans')
     s.menu.push({date:dateInput.val(),id:m.id});commit('Added')
    }),btn('Remove recipe',()=>{if(s.menu.some(p=>p.id===m.id))return say('Remove this recipe from your meal log first.');s.meals=s.meals.filter(x=>x!==m);commit()})))))
  }
  search.n.oninput=show
  add(card(kicker('Your own food labels'),title('Recipes and meals'),small('Enter values per serving from your label. Blank values stay unknown.'),
   el('details',el('summary','Save a food or recipe'),name.box,items.box,code.box,row(...macros.map(f=>f.box)),btn('Save recipe',()=>{
    if(!name.val()||macros.some(m=>m.num()<0||m.num()>100000))return say('Enter a name and check the label values.')
    if(code.val()&&s.meals.some(m=>m.code===code.val()))return say('That barcode is already saved.')
    s.meals.unshift({id:Date.now(),name:name.val(),code:code.val(),items:items.val(),macros:macros.map(m=>m.val()?m.num():null)});commit('Recipe saved')
   })),dateInput.box,search.box),list)
  show()
  const weekly=s.menu.filter(p=>p.date>=today()&&p.date<=plus(today(),6))
  const foods=new Map(s.meals.map(m=>[m.id,m]))
  for(const item of s.menu)if(item.source?.startsWith('mfp:'))foods.set(item.id,item)
  const byId=id=>foods.get(id)
  const groceries=new Map()
  for(const p of weekly){
   const m=byId(p.id);if(!m||p.source)continue
   const serving=/^([\d.]+ g) · USDA FDC \d+$/.exec(m.items)
   const ingredients=serving?m.name+' · '+serving[1]:m.items||m.name
   for(const ingredient of ingredients.split('\n').map(x=>x.trim()).filter(Boolean))groceries.set(ingredient,(groceries.get(ingredient)||0)+1)
  }
  add(paid?card(title('Shopping list · next 7 days'),...Array.from(groceries,([v,n])=>text(n+' × '+v)),small('Counts are servings. Check quantities against each recipe.')):upgrade('Plan meals and build shopping lists'))
  for(const d of [...new Set(s.menu.map(p=>p.date))].sort().reverse()){
   const entries=s.menu.filter(p=>p.date===d&&byId(p.id))
   const report=macros.map((m,i)=>entries.every(p=>byId(p.id).macros[i]!==null)?m.box.textContent+' '+fmt(entries.reduce((sum,p)=>sum+byId(p.id).macros[i],0)):null).filter(Boolean)
   add(card(title(date(d)),small(report.join(' · ')),...entries.map(p=>row(text(byId(p.id).name),btn('Remove',()=>{s.menu.splice(s.menu.indexOf(p),1);commit()})))))
  }
 }
 function routes(){
  if(!paid&&!s.routes.length){add(card(title('Route planner'),text('Save private route outlines for offline reference.'),upgrade('Create routes')));return}
  const titleField=field('Route name','','text',50),coords=field('Paste GPX or latitude,longitude pairs, one per line','','area',320000)
  const addPoint=btn('Add current location',()=>{if(!host.position)return say('Location is unavailable.')
   host.position().then(p=>{coords.n.value+=(coords.n.value?'\n':'')+p.lat+','+p.lon},()=>say('Location unavailable. Paste points instead.'))})
  const file=field('Import GPX from this device','','file')
  file.n.accept='.gpx,application/gpx+xml'
  file.n.onchange=async()=>{
   const f=file.n.files?.[0]
   if(!f||f.size>1000000)return say('Choose a GPX file under 1 MB.')
   try{
    const points=parseRoute(await f.text())
    if(!points)return say('Choose a GPX track with 2 to 3,000 points.')
    coords.n.value=points.map(p=>p.join(',')).join('\n')
    if(!titleField.val())titleField.n.value=f.name.replace(/\.gpx$/i,'').slice(0,50)
   }catch{say('Unable to read this file.')}
  }
  if(paid)add(card(title('Private routes'),small('Routes stay in your training data. No public sharing. This draws straight lines between points, without street directions.'),titleField.box,file.box,coords.box,
   host.browser?addPoint:null,main('Save route',()=>{
    const points=parseRoute(coords.val());if(!points||!titleField.val())return say('Add a name and 2 to 3,000 valid points.')
    s.routes.unshift({title:titleField.val(),points});commit()
   })))
  for(const r of [...s.routes].sort((a,b)=>Number(!!b.star)-Number(!!a.star))){
   const canvas=el('canvas');canvas.width=700;canvas.height=380
   const c=canvas.getContext('2d'),ys=r.points.map(p=>p[0]),xs=r.points.map(p=>p[1])
   const x0=Math.min(...xs),y0=Math.max(...ys),factor=Math.cos(y0*Math.PI/180)
   const scale=Math.min(640/Math.max(1e-8,(Math.max(...xs)-x0)*factor),320/Math.max(1e-8,y0-Math.min(...ys)))
   c.lineWidth=6;c.strokeStyle='#a3e6ce';c.beginPath()
   r.points.forEach(([lat,lon],i)=>{const x=30+(lon-x0)*factor*scale,y=30+(y0-lat)*scale;if(i)c.lineTo(x,y);else c.moveTo(x,y)})
   c.stroke();c.fillStyle='#ffdf99';c.font='22px sans-serif';c.fillText('Start',30+(xs[0]-x0)*factor*scale,25+(y0-ys[0])*scale)
   const sheet=cues(r.points)
   const guide=el('details',el('summary','Route guide'),small('Estimated bends on your saved line. Check paths and signs before following it.'),
    ...sheet.map(c=>text(fmt(c.km)+' km · '+c.label)))
   const position=small('')
   const locate=btn('Check my position',()=>{
    if(!host.position)return say('Location unavailable.')
    host.position().then(p=>{
     const here=[p.lat,p.lon]
     const {offset,remaining,index,ambiguous}=routeProgress(r.points,here)
     const uncertain=ambiguous||offset>0.1||p.accuracyM>50
     position.textContent=fmt(offset)+' km from the outline · GPS ±'+Math.ceil(p.accuracyM)+' m. '+(uncertain?'Position uncertain. Check the route before continuing.':'About '+fmt(remaining)+' km left along the outline toward the finish. Next point '+(index+1)+'.')+ ' '+nextCue(sheet,{offset,remaining,ambiguous},p.accuracyM)
    },()=>say('Location unavailable.'))
   })
   const check=field('Check a position offline · latitude,longitude','','text',45)
   const offline=el('details',el('summary','Check distance remaining'),check.box,btn('Check coordinates',()=>{
    const pair=check.val().split(',')
    if(pair.length!==2||pair.some((x,i)=>!x.trim()||!Number.isFinite(Number(x))||Math.abs(Number(x))>(i?180:90)))return say('Check both coordinates.')
    const m=routeProgress(r.points,pair.map(Number))
    position.textContent=fmt(m.offset)+' km from the outline. '+(m.ambiguous||m.offset>0.1?'Position uncertain.':'About '+fmt(m.remaining)+' km left along this route. '+nextCue(sheet,m))
   }))
   add(card(title(r.title),small(fmt(trackDistance(r.points))+' km · route outline'),canvas,guide,host.routeMap?.(r.points),host.browser?locate:null,offline,position,btn(r.star?'Unfavourite':'Favourite',()=>{r.star=!r.star;commit()}),btn('Remove route',()=>{s.routes=s.routes.filter(t=>t!==r);commit()})))
  }
 }
 function render(){
  clearInterval(timer);say('');root.replaceChildren()
  const tabs=['Today','Plan','Library','Session','History','More']
  add(el('nav',...tabs.map(p=>btn(p,()=>{filter='All';go(p)},page===p?'chosen':''))))
  const pages={Today:dashboard,Recovery:recovery,Plan:plan,Library:browse,Session:session,History:history,Intervals:intervals,Plates:calculator,Meals:meals,Routes:routes,Challenge:together,
   More:()=>add(...[['Recovery','Recovery and readiness'],['Intervals','Run / walk timer'],['Plates','Plate calculator'],['Meals','Recipes and shopping'],['Routes','Private routes'],['Challenge','Weekly challenge']].map(([id,name])=>btn(name,()=>go(id))))}
  pages[page]()
  if(!tabs.includes(page))add(btn('Back to tools',()=>go('More')))
  add(output)
 }
 if(reconcile(s,host.completed||[]))commit('Guided workout saved')
 else render()
 const poll=setInterval(()=>{if(!root.isConnected){clearInterval(poll);return}
  if(!document.hidden&&s.pair)exchange()
  if(!document.hidden&&s.club)clubUpdate()
 },30000)
 if(s.pair)exchange()
 return ()=>{clearInterval(poll);alive=false;clearInterval(timer)}
}
