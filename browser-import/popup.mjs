import {captureVisibleCalendar} from './capture.mjs';
import {createExport} from './export.mjs';
const $=id=>document.getElementById(id);
const labels={'':'Не импортировать','work':'Смена','plan':'План','call':'Подработка','off':'Выходной','leave':'Отпуск','sick':'Больничный','missing':'Не работал'};
let current=[];
function render(rows){
  current=rows;$('rows').replaceChildren();
  for(const r of rows){
    const div=document.createElement('div');div.className='row';
    const day=document.createElement('span');day.textContent=String(r.day);
    const status=document.createElement('select');status.setAttribute('aria-label','Статус '+r.day);
    for(const [v,label] of Object.entries(labels)){const opt=document.createElement('option');opt.value=v;opt.textContent=label;status.append(opt);}
    status.value=r.status==='off'?'':r.status;
    const pay=document.createElement('input');pay.type='number';pay.min='0';pay.step='0.01';pay.placeholder='₽';pay.setAttribute('aria-label','Сумма '+r.day);
    const people=document.createElement('input');people.className='people';people.placeholder='Коллеги через ; (необязательно)';people.setAttribute('aria-label','Коллеги '+r.day);
    div.append(day,status,pay,people);$('rows').append(div);r.fields={status,pay,people};
  }
}
$('capture').onclick=async()=>{
  $('status').textContent='Читаю календарь…';$('editor').hidden=true;
  try{
    const [tab]=await chrome.tabs.query({active:true,currentWindow:true});
    if(!tab?.id)throw new Error('Нет активной вкладки');
    const [res]=await chrome.scripting.executeScript({target:{tabId:tab.id},func:captureVisibleCalendar});
    if(!res?.result||res.result.error)throw new Error(res?.result?.error||'Календарь недоступен');
    $('month').value=res.result.month;render(res.result.rows);$('editor').hidden=false;
    $('status').textContent='Сверьте предложенные статусы с кабинетом. Неопознанные даты не импортируются без вашего выбора. Суммы и коллеги заполняются по фактическим данным.';
  }catch(e){$('status').textContent=e.message||'Не удалось прочитать вкладку';}
};
$('fillPay').onclick=()=>{
  const value=$('defaultPay').value;
  if(value===''||!Number.isFinite(Number(value))||Number(value)<0)return;
  for(const r of current){const f=r.fields;if(['work','call'].includes(f.status.value)&&f.pay.value==='')f.pay.value=value;}
};
$('save').onclick=()=>{
  try{
    const payload=createExport($('month').value,current.map(r=>({day:r.day,status:r.fields.status.value,pay:r.fields.pay.value,people:r.fields.people.value})));
    const blob=new Blob([JSON.stringify(payload,null,2)],{type:'application/json'}),url=URL.createObjectURL(blob);
    const a=document.createElement('a');a.href=url;a.download='aperture-grafik-'+$('month').value+'.json';a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);
    $('status').textContent='Файл подготовлен. Откройте Aperture Grafik → AQSI → Импорт JSON из файла.';
  }catch(e){$('status').textContent=e.message;}
};
