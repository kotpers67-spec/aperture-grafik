import test from 'node:test';
import assert from 'node:assert/strict';
import {createExport} from './export.mjs';
test('exports explicitly chosen dates only, with no identity or session fields',()=>{
 const out=createExport('2026-02',[{day:1,status:'work',pay:'1200',people:'Тест'},{day:2,status:'plan'},{day:3,status:''}]);
 assert.deepEqual(out,{days:[{date:'2026-02-01',status:'work',planned:false,pay:1200,onDuty:['Тест']},{date:'2026-02-02',status:'work',planned:true,pay:0,onDuty:[]}]});
});
test('rejects duplicate or impossible dates and missing or invalid pay',()=>{
 for(const rows of [[{day:31,status:'work',pay:15}],[{day:2,status:'work'}],[{day:2,status:'work',pay:-1}],[{day:1,status:'off'},{day:1,status:'plan'}]]) assert.throws(()=>createExport('2026-02',rows));
});
