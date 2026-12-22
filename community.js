(()=>{
const $=id=>document.getElementById(id);
const u=window.trinityUpdates||{events:[],cancel:[],messages:[]};
const el=(tag,text)=>{const n=document.createElement(tag);n.textContent=text;return n};
const et=new Intl.DateTimeFormat('en-CA',{timeZone:'America/New_York',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
const parts=instant=>Object.fromEntries(et.formatToParts(instant).map(p=>[p.type,p.value]));
const t=parts(new Date()),today=t.year+'-'+t.month+'-'+t.day,hm=t.hour+':'+t.minute;
const label=(d,opts)=>new Date(d+'T12:00:00Z').toLocaleDateString('en-US',{timeZone:'UTC',...opts});
const messages=[];
if(u.notice&&(!u.through||u.through>=today))messages.push(u.notice);
for(const d of u.cancel.filter(d=>d>=today))messages.push('Sunday worship canceled on '+label(d,{month:'long',day:'numeric',year:'numeric'})+'.');
if(messages.length){
 $('notice').hidden=false;$('notice').textContent=messages.join('  •  ');
 const size=()=>document.body.style.setProperty('--notice',$('notice').offsetHeight+'px');
 size();new ResizeObserver(size).observe($('notice'));
}
function theme(dark){
 document.body.classList.toggle('night',dark);
 $('mode').setAttribute('aria-pressed',String(dark));$('mode').textContent=dark?'Light mode':'Dark mode';
}
try{theme(localStorage.getItem('trinityNight')==='yes')}catch{}
$('mode').onclick=()=>{const dark=!document.body.classList.contains('night');theme(dark);try{localStorage.setItem('trinityNight',dark?'yes':'no')}catch{}};
})();
