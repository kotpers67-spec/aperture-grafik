// Executed only after a click in the extension popup on the active tab.
// No network, page storage, cookies, hidden fields, or credentials.
export function captureVisibleCalendar(){
  const visible=e=>e instanceof HTMLElement&&e.getClientRects().length>0&&getComputedStyle(e).visibility==='visible'&&getComputedStyle(e).display!=='none';
  const months=['январь','февраль','март','апрель','май','июнь','июль','август','сентябрь','октябрь','ноябрь','декабрь'];
  const all=Array.from(document.querySelectorAll('h1,h2,h3,h4,div,span,p,button,[role="button"],td')).filter(visible);
  const headings=all.map(e=>(e.innerText||'').trim().toLowerCase()).filter(x=>/^(январь|февраль|март|апрель|май|июнь|июль|август|сентябрь|октябрь|ноябрь|декабрь) 20\d\d$/.test(x));
  const distinct=[...new Set(headings)];
  if(distinct.length!==1)return {error:'Не найден однозначный календарь. Откройте «Мой график» в авторизованном кабинете.'};
  const [name,year]=distinct[0].split(' '),m=months.indexOf(name)+1;
  const month=year+'-'+String(m).padStart(2,'0'),max=new Date(Number(year),m,0).getDate();
  const nums=all.filter(e=>/^\d{1,2}$/.test((e.innerText||'').trim())&&Number(e.innerText)>=1&&Number(e.innerText)<=max&&!Array.from(e.children).some(c=>visible(c)&&/^\d{1,2}$/.test((c.innerText||'').trim())));
  const groups=new Map();
  for(const e of nums){let p=e.parentElement;for(let i=0;p&&i<6;i++,p=p.parentElement){if(p===document.body)break;const list=groups.get(p)||[];list.push(e);groups.set(p,list);}}
  const candidates=[...groups].filter(([p,list])=>list.length===max&&new Set(list.map(e=>Number(e.innerText))).size===max);
  if(!candidates.length)return {error:'Сетка дат не распознана. Не буду угадывать данные.'};
  const [,grid]=candidates.sort((a,b)=>a[0].querySelectorAll('*').length-b[0].querySelectorAll('*').length)[0];
  const signature=e=>{const s=getComputedStyle(e);return [s.backgroundColor,s.borderTopColor,s.borderTopStyle,s.borderTopWidth].join('|');};
  const legend=new Map();
  for(const e of all){const t=(e.innerText||'').trim().toLowerCase(),status={'смена':'work','план':'plan','выходной':'off'}[t];if(!status)continue;const p=e.parentElement;if(!p)continue;const icons=[...p.children].filter(c=>c!==e&&visible(c)&&!(c.innerText||'').trim());if(icons.length===1){const sig=signature(icons[0]);const a=legend.get(sig)||new Set();a.add(status);legend.set(sig,a);}}
  function statusOf(e){
    for(let i=0,p=e;p&&i<3;i++,p=p.parentElement){
      const label=((p.getAttribute('aria-label')||'')+' '+(p.getAttribute('title')||'')).toLowerCase();
      if(/план/.test(label))return 'plan';
      if(/выходной/.test(label))return 'off';
      if(/смена|работал/.test(label))return 'work';
      const hits=legend.get(signature(p));if(hits?.size===1)return [...hits][0];
    }
    return '';
  }
  return {month, rows:grid.map(e=>({day:Number(e.innerText),status:statusOf(e)})).sort((a,b)=>a.day-b.day)};
}
