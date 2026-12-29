export function createExport(month,rows) {
  if (!/^20\d\d-(0[1-9]|1[0-2])$/.test(month)) throw new Error('Проверьте месяц');
  const [year,m]=month.split('-').map(Number);
  const max=new Date(year,m,0).getDate();
  const valid=new Set(['work','plan','call','off','leave','sick','missing']);
  const seen=new Set(), days=[];
  for(const row of rows){
    if(!row.status) continue;
    if(!valid.has(row.status)||!Number.isInteger(row.day)||row.day<1||row.day>max||seen.has(row.day))throw new Error('Некорректная или повторная дата');
    const needsPay=row.status==='work'||row.status==='call';
    const raw=String(row.pay??'').trim();
    if(needsPay&&!raw)throw new Error('Введите начисление за '+row.day+' число; если начислений пока нет, укажите 0');
    const pay=raw?Number(raw):0;
    if(!Number.isFinite(pay)||pay<0||pay>10000000)throw new Error('Некорректная сумма');
    const onDuty=String(row.people??'').split(';').map(s=>s.trim()).filter(Boolean);
    if(onDuty.length>30||onDuty.some(n=>n.length>120))throw new Error('Проверьте список коллег');
    seen.add(row.day);
    days.push({date:month+'-'+String(row.day).padStart(2,'0'),status:row.status==='plan'?'work':row.status,planned:row.status==='plan',pay,onDuty});
  }
  if(!days.length)throw new Error('Сначала отметьте хотя бы одну дату');
  return {days};
}
