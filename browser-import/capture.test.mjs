import test from 'node:test';
import assert from 'node:assert/strict';
import {captureVisibleCalendar} from './capture.mjs';
class El {
 constructor(text='',children=[],attrs={}) { this.innerText=text;this.children=children;this.attrs=attrs;this.parentElement=null;for(const c of children)c.parentElement=this; }
 getClientRects(){return [1]}
 querySelectorAll(){return this.children.flatMap(c=>[c,...c.querySelectorAll()])}
 getAttribute(k){return this.attrs[k]||null}
}
globalThis.HTMLElement=El;
globalThis.getComputedStyle=()=>({visibility:'visible',display:'block',backgroundColor:'transparent',borderTopColor:'transparent',borderTopStyle:'none',borderTopWidth:'0px'});
test('reads labelled visible calendar; ambiguous days are left blank',()=>{
 const heading=new El('Декабрь 2026');
 const grid=new El('',Array.from({length:31},(_,i)=>new El(String(i+1),[],i===0?{'aria-label':'1 декабря, смена'}:i===1?{'title':'2 декабря, план'}:{})));
 globalThis.document={body:new El('',[heading,grid]),querySelectorAll(){return this.body.querySelectorAll()}};
 const result=captureVisibleCalendar();
 assert.equal(result.month,'2026-12');assert.equal(result.rows.length,31);
 assert.equal(result.rows[0].status,'work');assert.equal(result.rows[1].status,'plan');assert.equal(result.rows[2].status,'');
});
test('refuses login page and calendar with duplicate dates',()=>{
 globalThis.document={body:new El('',[new El('Вход по приглашению')]),querySelectorAll(){return this.body.querySelectorAll()}};
 assert.ok(captureVisibleCalendar().error);
 const grid=new El('',Array.from({length:31},()=>new El('1')));
 globalThis.document={body:new El('',[new El('Декабрь 2026'),grid]),querySelectorAll(){return this.body.querySelectorAll()}};
 assert.ok(captureVisibleCalendar().error);
});
