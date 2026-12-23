// Builds the Excel backup in the layout of the club's master roster workbook: same tabs, order,
// headers and colours, filled from the live data. Loaded only when someone presses the button.
// Nothing here holds real names or numbers; everything comes from `data` at the time of the download.
(() => {
const NAVY='FF1C4587', WHITE='FFFFFFFF', BLACK='FF000000';
const SEATS=56;
const DIVISIONS='Accounting,Consulting,Finance,Impact Consulting,International,Marketing,Real Estate,Tech,Student Athlete';
const CITIES='Chicago,New York,Washington DC,Boston,Milwaukee,Virtual,San Diego,On Campus,Indianapolis,Cincinnati,Minneapolis,Philadelphia,Seattle,Tampa,Wichita,Nashville,Detroit,San Francisco,Miami,Austin,Orlando';
const TEAM_COLORS=['FFD9EAD3','FFFFF2CC','FFD0E0E3','FFC9DAF8','FFD9D2E9','FFF4CCCC'];
const BUS_COLORS=['FFF9CB9C','FFB6D7A8','FFFFD8E9','FFCFE2F3','FFD9D2E9'];

// ---- values ----
const txt=v=>String(v??'').replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\ufffe\uffff]/g,'').slice(0,32767);
const val=v=>typeof v==='string'?(txt(v)||null):(v??null);
const division=d=>d==='Student-Athlete'?'Student Athlete':txt(d);
const iso=s=>/^\d{4}-\d{2}-\d{2}$/.test(s||'')?new Date(s+'T00:00:00Z'):null;
const md=s=>{const [,m,d]=s.split('-').map(Number);return m+'/'+d};
// Ids and phone numbers go in as numbers, as in the original, unless that would lose something.
const digits=(v,len)=>{const s=txt(v).trim();return new RegExp(`^[1-9]\\d{${len-1}}$`).test(s)?+s:s||null};
// "5:30" -> a time cell; "5:30 - 8" and the like stay as text.
const clock=v=>{const m=/^(\d{1,2}):(\d{2})(?::\d{2})?$/.exec(txt(v).trim());return m&&+m[1]<24&&+m[2]<60?(+m[1]*60+ +m[2])/1440:txt(v)||null};
function travelDate(t={}){
  if(iso(t.date)){
    if(!iso(t.dateEnd)||t.dateEnd===t.date)return iso(t.date);
    if(t.dateEnd>t.date)return `${md(t.date)}-${md(t.dateEnd)}/${t.dateEnd.slice(0,4)}`;
    return txt(t.dateText)||iso(t.date); // a return date before the trip is a typo, so don't print it as a range
  }
  return txt(t.dateText)||(t.virtual?'VIRTUAL':null);
}
const comments=t=>{const c=txt(t.comments);return t.overnight&&!/overnight/i.test(c)?(c?c+'; OVERNIGHT':'OVERNIGHT'):c||null};
const isChicago=t=>/^chicago\b/i.test(txt(t.city).trim());
const isNYC=t=>/^(new york( city)?|nyc|manhattan|brooklyn)\b/i.test(txt(t.city).trim());
const noTravel=t=>!!t.virtual||/^(virtual|on campus)\b/i.test(txt(t.city).trim());
const byDate=(a,b)=>(a.travel.date||'9999').localeCompare(b.travel.date||'9999');

// ---- styling ----
const fill=c=>({type:'pattern',pattern:'solid',fgColor:{argb:c}});
const font=(o={})=>({name:'Calibri',size:10,color:{argb:BLACK},...o});
const head={font:font({bold:true,color:{argb:WHITE}}),fill:fill(NAVY),alignment:{horizontal:'center'}};
const THIN={style:'thin'},BOX={left:THIN,right:THIN,top:THIN,bottom:THIN};
function sheet(wb,name,widths,opt={}){
  const ws=wb.addWorksheet(name,{state:opt.hidden?'hidden':'visible',properties:{defaultRowHeight:15.75},views:[opt.freeze?{state:'frozen',...opt.freeze}:{state:'normal'}]});
  widths.forEach((w,i)=>ws.getColumn(i+1).width=w);
  return ws;
}
function put(ws,r,c,v,style){const cell=ws.getCell(r,c);if(v!==undefined)cell.value=val(v);if(style)Object.assign(cell,style);return cell}
function headers(ws,r,names,style=head){names.forEach((n,i)=>n!==null&&put(ws,r,i+1,n,style))}
function rowOf(ws,r,values,style,by={}){values.forEach((v,i)=>put(ws,r,i+1,v,{...style,...by[i]}))}
const list=(ws,ref,items)=>ws.dataValidations.add(ref,{type:'list',allowBlank:true,showErrorMessage:false,formulae:[`"${items}"`]});
const DATE={numFmt:'m/d',alignment:{horizontal:'right'}},WRAP={alignment:{horizontal:'left',vertical:'top',wrapText:true}};

// ---- the workbook ----
function build(ExcelJS,data,season){
  const wb=new ExcelJS.Workbook();wb.created=wb.modified=data.at||new Date();
  const cmp=(a,b)=>txt(a).localeCompare(txt(b),'en',{numeric:true,sensitivity:'base'});
  const P=data.projects.filter(p=>p.season===season).map(p=>({...p,travel:p.travel||{},status:p.status||{},rooms:p.rooms||[]}))
    .sort((a,b)=>cmp(a.division,b.division)||cmp(a.name,b.name));
  const teams=new Map(P.map(p=>[p.id,[]]));
  for(const m of data.members)teams.get(m.projectId)?.push(m);
  const lead=m=>m.position==='Project Leader';
  for(const t of teams.values())t.sort((a,b)=>lead(b)-lead(a)||cmp(a.last,b.last)||cmp(a.first,b.first));
  const people=p=>Math.max(+p.teamSize||0,teams.get(p.id).length);
  const base={font:font()},left={font:font(),alignment:{horizontal:'left'}},right={font:font(),alignment:{horizontal:'right'}};

  // 1. Confirmed Projects
  {const ws=sheet(wb,'Confirmed Projects',[14.4,50.7,30,35.7,39.3,13,13,22.5],{freeze:{xSplit:2,ySplit:2}});
   const h={...head,alignment:{horizontal:'left',vertical:'top',wrapText:true}};
   for(let c=1;c<=5;c++)put(ws,1,c,c===1?'Division':undefined,h);
   headers(ws,2,['Division','Company','Contact Names','Contact Emails','Commentary',null,null,'Meeting Time'],h);
   P.forEach((p,i)=>rowOf(ws,i+3,[division(p.division),p.name,p.contacts,p.contactEmails,p.commentary,null,null,p.meetingTime],{font:font(),alignment:{vertical:'top',wrapText:true}}));
   ws.autoFilter=`A2:E${P.length+2}`}

  // 2. Meeting Room Reservations. Finance rooms without SAO approval sit in the side table, as in the original.
  {const ws=sheet(wb,'Meeting Room Reservations',[34.1,30,31,11,8,14.9,27.9,15.9,13,14]);
   ws.getRow(1).height=76.5;for(let c=1;c<=10;c++)put(ws,1,c,undefined,{fill:fill(NAVY)});
   put(ws,1,7,'ADDITIONAL FINANCE ROOMS',{...head,font:font({bold:true,size:12,color:{argb:WHITE}})});
   headers(ws,2,['Division','Project','Meeting Room','Day','Time','Approved by SAO','Project','Room','Day','Meeting Time']);
   const days=['monday','tuesday','wednesday','thursday','friday','saturday','sunday'],di=d=>(days.indexOf(txt(d).toLowerCase())+8)%8;
   const all=P.flatMap(p=>p.rooms.map(r=>({p,r}))).sort((a,b)=>di(a.r.day)-di(b.r.day)||cmp(a.r.time,b.r.time)||cmp(a.r.room,b.r.room));
   const extra=x=>x.p.division==='Finance'&&!x.r.sao,g={font:font(),fill:fill('FFB6D7A8'),alignment:{horizontal:'center'}},time={numFmt:'h:mm'};
   all.filter(x=>!extra(x)).forEach(({p,r},i)=>{rowOf(ws,i+3,[division(p.division),p.name,r.room,r.day,clock(r.time)],r.sao?g:{...g,fill:fill('FFEFEFEF')},{4:time});put(ws,i+3,6,r.sao?'✅':null,{font:font(),alignment:{horizontal:'center'}})});
   all.filter(extra).forEach(({p,r},i)=>[p.name,r.room,r.day,clock(r.time)].forEach((v,j)=>put(ws,i+3,j+7,v,{...g,alignment:{horizontal:j===3?'right':'left'},border:BOX,...(j===3?time:{})})))}

  // 3. Project Leaders
  {const ws=sheet(wb,'Project Leaders',[15.6,24,15.6,14.1,13.1,24,15.6,13.9,14.1,15.6,24,15.6,13,13,13,24,13,30,16,17.4,18,24.9,27.5,24.9,24,23.5,26,24.6],{freeze:{xSplit:2,ySplit:1}});
   const pl=n=>[`PL ${n} Last Name`,`PL ${n} First Name`,`PL ${n} 900 Number`,`PL ${n} email`,`PL ${n} cell #`];
   headers(ws,1,['Division','Project',...pl(1),...pl(2),...pl(3),'Address','Travel Location','Overnight Yes/No','Travel Date','Form of Transportation','PL Meeting w/ Monica Link Sent?','PL Meeting with Monica Status','ND Central Request Approved','Link to ND Central Requests','All Team General Dues are Paid','All Team Travel Dues are paid']);
   P.forEach((p,i)=>{const r=i+2,t=p.travel,s=p.status,L=teams.get(p.id).filter(lead);
     const who=[0,1,2].flatMap(n=>{const m=L[n];return m?[m.last,m.first,digits(m.nd900,9),m.email,digits(m.cell,10)]:[null,null,null,null,null]});
     const monica=txt(s.monicaStatus)||(s.monicaLinkSent?'Pending':'Link not shared'),city=txt(t.city).trim();
     rowOf(ws,r,[division(p.division),p.name,...who,t.address,city,t.overnight?'Yes':'No',travelDate(t),t.transport||(t.chicagoBus?'Chicago bus':null),monica,
       {formula:`IF(S${r}="Chicago","NA",W${r})`,result:city.toLowerCase()==='chicago'?'NA':monica},s.ndCentral||null,s.ndCentralLink,s.generalDues?'Yes':'No',s.travelDues?'Yes':'No'],left,{20:{numFmt:'mmmm d, yyyy'}})});
   if(P.length)list(ws,`W2:W${P.length+1}`,'Completed,Pending,Link not shared');
   ws.autoFilter=`A1:AB${P.length+1}`}

  // 4. Travel Teams: everyone entered, then one empty row for each planned place still open.
  {const ws=sheet(wb,'Travel Teams',[17,24,28.4,17.4,17,26,16,13,15,30],{freeze:{xSplit:0,ySplit:1}});
   const f=o=>({name:'Roboto',size:10,color:{argb:'FF434343'},...o});
   headers(ws,1,['Division','Project','Member Last Name','Member First Name','900 Number','Member email','Member cell #','Date of Birth','Position','Notes'],{...head,font:f({bold:true,color:{argb:WHITE}})});
   let r=2;
   P.forEach((p,i)=>{const t=teams.get(p.id),color=fill(TEAM_COLORS[i%TEAM_COLORS.length]);
     for(let n=0;n<people(p);n++,r++){const m=t[n]||{position:'Travel Team'};
       rowOf(ws,r,[division(p.division),p.name,m.last,m.first,digits(m.nd900,9),m.email,digits(m.cell,10),iso(m.dob)||txt(m.dob),m.position,m.notes],{font:f(),alignment:{horizontal:'left'}},
         {0:{alignment:{horizontal:'right'}},1:{fill:color,alignment:{horizontal:'center'}},7:{numFmt:'mm-dd-yy',alignment:{horizontal:'right'}}})}});
   if(r>2)list(ws,`A2:A${r-1}`,DIVISIONS);
   ws.autoFilter=`A1:J${r-1}`}

  // Counts follow the Travel Teams tab, unless two projects share a division and name.
  const names=new Map();for(const p of P){const k=(division(p.division)+'|'+p.name).toLowerCase();names.set(k,(names.get(k)||0)+1)}
  const count=(p,r,D,N)=>names.get((division(p.division)+'|'+p.name).toLowerCase())===1&&!/[*?~]|^[<>=]/.test(p.name)
    ?{formula:`COUNTIFS('Travel Teams'!$A:$A,${D}${r},'Travel Teams'!$B:$B,${N}${r})`,result:people(p)}:people(p);
  const entered=p=>teams.get(p.id).length>=people(p)&&people(p)>0?'Y':'N';
  const submitted=p=>/^(submitted|approved)$/i.test(txt(p.status.ndCentral))?'✅':null;

  // 5. Travel Dates and Location
  {const ws=sheet(wb,'Travel Dates and Location',[18.3,24,16.1,16.3,41.7,13,23.3,24.1,26.1,24.1,30]);
   headers(ws,1,['Division','Project','Date','City','Address','Chicago Bus?','Comments','Travel Team Entered?','Number of travel team members','SAO Status','Hotel Address if overnight']);
   P.forEach((p,i)=>{const t=p.travel,r=i+2;rowOf(ws,r,[division(p.division),p.name,travelDate(t),t.city,t.address,t.chicagoBus?'Y':'N',comments(t),entered(p),count(p,r,'A','B'),t.sao,t.hotel],left,{0:right,1:right,2:DATE})});
   if(P.length){const e=P.length+1;list(ws,`A2:A${e}`,DIVISIONS);list(ws,`D2:D${e}`,CITIES);list(ws,`F2:F${e}`,'Y,N');list(ws,`H2:H${e}`,'Y,N')}}

  // 6. Bus Chaperone Sign Up
  const bus=data.bus.filter(b=>!b.season||b.season===season).sort((a,b)=>(a.date||'9999').localeCompare(b.date||'9999')||cmp(a.location,b.location));
  {const n=Math.max(6,...bus.map(b=>(b.chaperones||[]).length));
   const ws=sheet(wb,'Bus Chaperone Sign Up',[15.4,24,18,24,...Array(n).fill(22),30]);
   const g=(o={})=>({name:'Garamond',size:12,color:{argb:BLACK},...o});
   headers(ws,1,['Date','Day of Week','Location','Team',...Array.from({length:n},(_,i)=>`Bus ${i+1} Chaperone`),'Notes'],{font:g({bold:true}),alignment:{horizontal:'center'},border:BOX});
   bus.forEach((b,i)=>{const d=iso(b.date),c=b.chaperones||[];
     rowOf(ws,i+2,[d,d?d.toLocaleDateString('en-US',{weekday:'long',timeZone:'UTC'}):null,b.location,b.team,...Array.from({length:n},(_,j)=>c[j]),b.notes],{font:g()},{0:{numFmt:'m/d',alignment:{horizontal:'center'}},1:{alignment:{horizontal:'center'}},2:{alignment:{horizontal:'center'}}})});
   const at=Math.max(12,bus.length+4),a=o=>({font:{name:'Arial',size:10,...o}});
   put(ws,at,2,'Chaperone',a({bold:true}));put(ws,at,3,'900 Number',a({bold:true}));
   [...data.chaperones].sort((x,y)=>cmp(x.name,y.name)).forEach((c,i)=>{put(ws,at+1+i,2,c.name,a());put(ws,at+1+i,3,digits(c.nd900,9),{...a(),alignment:{horizontal:'right'}})})}

  // Draws one coloured block with its big merged label. Returns the next free row.
  const block=(ws,r0,items,color,cells,label)=>{
    items.forEach((p,i)=>cells(p,r0+i,{font:font(),fill:fill(color)}));
    for(const l of label){put(ws,r0,l.c,l.text,{font:font({size:l.size||20}),fill:fill(l.color||color),alignment:{horizontal:'center',vertical:'middle',wrapText:true}});
      const end=l.end||r0+items.length-1;if(end>r0)ws.mergeCells(r0,l.c,end,l.c)}
    return r0+items.length;
  };

  // 7. Chicago bus breakdown: one block per bus day, then Chicago trips without the bus.
  {const ws=sheet(wb,'Chicago bus breakdown',[37.7,18.3,40,16.1,16.3,41.7,18.5,23.3,24.1]);
   headers(ws,1,[null,'Division','Project','Date','City','Address','# of travel team members (with PLs)','Comments','SAO Status']);put(ws,1,1,undefined,head);
   const onBus=P.filter(p=>p.travel.chicagoBus),dates=[...new Set(onBus.map(p=>p.travel.date||''))].sort((a,b)=>(a||'9999').localeCompare(b||'9999'));
   const cells=(p,r,st)=>rowOf(ws,r,[undefined,division(p.division),p.name,travelDate(p.travel),p.travel.city,p.travel.address,count(p,r,'B','C'),comments(p.travel),p.travel.sao],st,{0:{fill:undefined},1:{alignment:{horizontal:'right'}},2:{alignment:{horizontal:'right'}},3:DATE,6:WRAP});
   let r=4;
   dates.forEach((d,i)=>{const L=onBus.filter(p=>(p.travel.date||'')===d),n=L.reduce((s,p)=>s+people(p),0),b=Math.ceil(n/SEATS);
     const label=`CHICAGO BUS ${d?'DAY '+(i+1):'- NO DATE YET'}:\n${L.length} team${L.length===1?'':'s'} - ${n} ppl\n${b} ${SEATS}-passenger bus${b===1?'':'es'} needed`;
     // The label needs about 100 points of height even when the day has one team.
     if(L.length<8)for(let k=0;k<L.length;k++)ws.getRow(r+k).height=Math.max(15.75,Math.ceil(110/L.length));
     r=block(ws,r,L,BUS_COLORS[i%BUS_COLORS.length],cells,[{c:1,text:label}])+1});
   const other=P.filter(p=>!p.travel.chicagoBus&&isChicago(p.travel)&&!noTravel(p.travel)).sort(byDate);
   if(other.length)r=block(ws,r,other,'FFFFF2CC',cells,[{c:1,text:'OTHER DATES'}]);
   if(r>4)list(ws,`B4:B${r-1}`,DIVISIONS)}

  // 8. non-chicago
  {const ws=sheet(wb,'non-chicago',[31.5,3,31.5,18.3,40,18,16.3,44.7,14,18,24.1,30]);
   headers(ws,1,[null,null,'Submitted? (bart/sawaka)','Division','Project','Date','City','Address','# of travel team members (with PLs)','Comments','SAO Status','Hotel Address if overnight']);put(ws,1,1,undefined,head);
   const rest=P.filter(p=>!p.travel.chicagoBus&&(noTravel(p.travel)||!isChicago(p.travel)));
   const busPlaces=new Set(bus.map(b=>txt(b.location).trim().toLowerCase()).filter(x=>x&&x!=='chicago'));
   const drive=t=>t.transport?/bus|coach|van|drive|car\b/i.test(t.transport):busPlaces.has(txt(t.city).trim().toLowerCase())||/^(milwaukee|indianapolis|cincinnati|detroit)\b/i.test(txt(t.city).trim());
   const G={fly:[],nyc:[],bus:[],stay:[],none:[]};
   for(const p of rest){const t=p.travel;(noTravel(t)?G.stay:!txt(t.city).trim()?G.none:drive(t)?G.bus:isNYC(t)?G.nyc:G.fly).push(p)}
   Object.values(G).forEach(g=>g.sort(byDate));
   const cells=(p,r,st)=>rowOf(ws,r,[undefined,undefined,undefined,division(p.division),p.name,travelDate(p.travel),p.travel.city,p.travel.address,count(p,r,'D','E'),comments(p.travel),p.travel.sao,p.travel.hotel],st,
     {0:{fill:undefined},1:{fill:undefined},2:{fill:undefined},3:{alignment:{horizontal:'right'}},4:{alignment:{horizontal:'right'}},5:DATE,8:WRAP,9:{font:font({bold:true})}});
   let r=3;const tall=n=>{if(n===1)ws.getRow(r).height=42};
   if(G.fly.length||G.nyc.length){
     const start=r,color=['FFB6D7A8','FFEAD1DC'];
     [G.fly,G.nyc].forEach((g,i)=>{if(g.length){tall(g.length);r=block(ws,r,g,color[i],cells,[{c:3,text:i?'NYC':'Non-NYC'}])+1}});
     put(ws,start,1,'FLIGHT',{font:font({size:30}),fill:fill('FFFFE599'),alignment:{horizontal:'center',vertical:'middle'}});if(r-2>start)ws.mergeCells(start,1,r-2,1)}
   if(G.bus.length){tall(G.bus.length);r=block(ws,r,G.bus,'FFFCE5CD',cells,[{c:1,text:'BUS',size:30,color:'FFA4C2F4'},{c:3,text:'VARIOUS'}])+1}
   if(G.stay.length){tall(G.stay.length);r=block(ws,r,G.stay,'FFCFE2F3',cells,[{c:1,text:'Not traveling'}])+1}
   if(G.none.length){tall(G.none.length);r=block(ws,r,G.none,'FFEFEFEF',cells,[{c:1,text:'No location yet'}])+1}
   if(r>3)list(ws,`D3:D${r-1}`,DIVISIONS)}

  // 9. BartSawaka, and 10. the hidden copy of the travel tab that lists teams not on the Chicago bus.
  {const ws=sheet(wb,'BartSawaka',[11.9,12.1,18.3,29.6,16.1,16.3,41.7,13,23.3,24.1,26.1,24.1,30]);
   headers(ws,1,['Submitted?','Chicago bus','Division','Project','Date','City','Address','Chicago Bus?','Comments','Travel Team Entered?','Number of travel team members','SAO Status','Hotel Address if overnight']);
   P.forEach((p,i)=>{const t=p.travel,r=i+2;rowOf(ws,r,[submitted(p),!!t.chicagoBus,division(p.division),p.name,travelDate(t),t.city,t.address,t.chicagoBus?'Y':'N',comments(t),entered(p),count(p,r,'C','D'),t.sao,t.hotel],left,{0:{alignment:{horizontal:'center'}},1:{alignment:{horizontal:'center'}},2:right,3:right,4:DATE})});
   ws.autoFilter=`A1:M${P.length+1}`}
  {const ws=sheet(wb,'Copy of Travel Dates and Locati',[19.3,18.3,24,16.1,16.3,41.7,13,23.3,24.1,26.1,24.1,30],{hidden:true});
   headers(ws,1,['Submitted? (bart/sawaka)','Division','Project','Date','City','Address','Chicago Bus?','Comments','Travel Team Entered?','Number of travel team members','SAO Status','Hotel Address if overnight']);
   P.filter(p=>!p.travel.chicagoBus).forEach((p,i)=>{const t=p.travel,r=i+2;rowOf(ws,r,[submitted(p),division(p.division),p.name,travelDate(t),t.city,t.address,'N',comments(t),entered(p),count(p,r,'B','C'),t.sao,t.hotel],left,{0:{alignment:{horizontal:'center'}},1:right,2:right,3:DATE})})}

  // 11. Company Bios for Website
  {const ws=sheet(wb,'Company Bios for Website',[18,30,80],{hidden:true});const w={font:font(),alignment:{vertical:'top',wrapText:true}};
   headers(ws,1,['Division','Company','Bio'],{...w,font:font({bold:true})});
   P.forEach((p,i)=>rowOf(ws,i+2,[division(p.division),p.name,p.bio],w))}

  wb.views=[{activeTab:0,firstSheet:0,visibility:'visible',x:0,y:0,width:23000,height:13800}];
  return wb;
}
window.SIBCBackup={build};
})();
