// iPhone side. Loaded before everything else; does nothing on other devices.
(function(){'use strict';
if(!CanvasRenderingContext2D.prototype.roundRect)CanvasRenderingContext2D.prototype.roundRect=function(x,y,w,h,r){r=Math.min(r||0,w/2,h/2);this.moveTo(x+r,y);this.arcTo(x+w,y,x+w,y+h,r);this.arcTo(x+w,y+h,x,y+h,r);this.arcTo(x,y+h,x,y,r);this.arcTo(x,y,x+w,y,r);this.closePath();};
// sound even when the ring switch is on silent
try{if(navigator.audioSession)navigator.audioSession.type='auto';}catch(e){}
window.KHQUIET=on=>{try{if(navigator.audioSession)navigator.audioSession.type=on?'play-and-record':'playback';}catch(e){}};KHQUIET(false);
const H=window.webkit&&webkit.messageHandlers&&webkit.messageHandlers.kh;if(!H)return;
const call=(cmd,o)=>H.postMessage(Object.assign({cmd},o||{})),b64=u=>{let s='';for(let i=0;i<u.length;i+=32768)s+=String.fromCharCode.apply(null,u.subarray(i,i+32768));return btoa(s);},CH=1572864;let sent='';
class Recorder{
  constructor(voice,err){this.call=voice;this.rt=.25;this.err=err||0;this.lv=0;this.f0=0;}
  async open(){if(!await call('mic'))throw Object.assign(new Error('mic'),{denied:true});}
  async go(o,ctx){const key=JSON.stringify([o.proj.clips.filter(k=>k.tr!==o.skip),o.proj.id,o.proj.tracks.filter((t,i)=>i+1!==o.skip),o.proj.tracks.map(t=>t.solo),o.proj.beat,o.proj.bpm,o.proj.off,o.proj.dly,o.proj.loud,o.a,o.end,o.pos,o.skip,o.spk,o.count,o.met]);
    if(key!==sent||!this.constructor.bk){sent='';const b=this.constructor.bk=await KH.backing(o.proj,o.get,o),u=new Uint8Array(b.pcm.buffer);await call('playBegin',{ch:b.ch});for(let i=0;i<u.length;i+=CH)await call('playChunk',{d:b64(u.subarray(i,i+CH))});sent=key;}
    window.khTick=(t,i,a)=>{if(this.at)this.at(t);for(let k=0;k<a.length;k+=2){const p=Math.max(-a[k],a[k+1]);this.lv=Math.max(p,this.lv*.82);if(this.cb)this.cb(i+k/2,a[k],a[k+1],p);}};
    await Promise.race([ctx.suspend(),new Promise(r=>setTimeout(r,500))]);const r=await call('recStart',{call:!!this.call,level:o.level});if(r.err){ctx.resume().catch(()=>{});throw new Error(r.err);}this.t=r.t;this.f0=(this.rt-r.a0-this.err)*48000;this.on=true;}
  async stop(){this.on=false;window.khTick=null;const r=await call('recStop');if(r.err)throw new Error(r.err);let mic=new Int16Array(await (await fetch('rec.pcm?'+Date.now())).arrayBuffer());call('recDone');
    if(r.sr!==48000){const o=new OfflineAudioContext(1,Math.max(1,Math.ceil(mic.length*48000/r.sr)),48000),b=o.createBuffer(1,Math.max(1,mic.length),r.sr),c=b.getChannelData(0);for(let i=0;i<mic.length;i++)c[i]=mic[i]/32767;const s=o.createBufferSource();s.buffer=b;s.connect(o.destination);s.start();mic=KH.i16((await o.startRendering()).getChannelData(0));}
    // the music as it was played, laid beside the microphone a fixed step early
    const bk=this.constructor.bk.mono,ref=new Int16Array(mic.length),sh=Math.round((this.rt-r.a0-this.err)*48000);for(let i=Math.max(0,-sh);i<ref.length&&i+sh<bk.length;i++)ref[i]=bk[i+sh];return {mic,ref,f0:sh,sr:48000,rt:this.rt,err:this.err};}
  close(){this.on=false;window.khTick=null;}
}
window.KHIOS={route:window.KHROUTE||'speaker',Recorder,shared:()=>call('shared'),
  async save(name,u8,share){await call('saveBegin',{name});for(let i=0;i<u8.length;i+=CH)if(!await call('saveChunk',{d:b64(u8.subarray(i,i+CH))}))return false;return call('saveEnd',{share});}};
window.khRoute=r=>{KHIOS.route=r;if(window.onRoute)onRoute();};
})();
