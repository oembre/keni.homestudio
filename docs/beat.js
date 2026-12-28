// Finds the tempo and the first downbeat of an instrumental. Runs in a worker, and in Node for tests.
(function(root){'use strict';
function fftInit(n){const c=new Float32Array(n/2),s=new Float32Array(n/2),r=new Uint32Array(n);for(let i=0;i<n/2;i++){c[i]=Math.cos(2*Math.PI*i/n);s[i]=-Math.sin(2*Math.PI*i/n);}const b=Math.log2(n);for(let i=0;i<n;i++){let x=0;for(let j=0;j<b;j++)if(i>>j&1)x|=1<<(b-1-j);r[i]=x;}return (re,im)=>{for(let i=0;i<n;i++){const j=r[i];if(j>i){let t=re[i];re[i]=re[j];re[j]=t;t=im[i];im[i]=im[j];im[j]=t;}}for(let h=1;h<n;h<<=1){const st=n/(2*h);for(let i=0;i<n;i+=2*h)for(let j=0;j<h;j++){const w=j*st,a=i+j,d=a+h,x=re[d]*c[w]-im[d]*s[w],y=re[d]*s[w]+im[d]*c[w];re[d]=re[a]-x;im[d]=im[a]-y;re[a]+=x;im[a]+=y;}}};}
const N=1024;
function features(x,sr,cb){ // x mono; works near 22 kHz
  const dec=Math.max(1,Math.round(sr/22050)),fs=sr/dec,n=Math.floor(x.length/dec),y=new Float32Array(n);for(let i=0;i<n;i++){let s=0;for(let k=0;k<dec;k++)s+=x[i*dec+k];y[i]=s/dec;}
  const hop=Math.round(fs/100),fps=fs/hop,F=Math.max(1,Math.floor((n-N)/hop)),ft=fftInit(N),w=new Float32Array(N);for(let i=0;i<N;i++)w[i]=.5-.5*Math.cos(2*Math.PI*i/N);
  const ed=[0];let f=0;while(f<fs/2*.9){f=f<500?f+90:f*1.19;ed.push(Math.min(N/2,Math.round(f/fs*N)));}const B=ed.length-1,pv=new Float32Array(B),all=new Float32Array(F),low=new Float32Array(F),mid=new Float32Array(F),re=new Float32Array(N),im=new Float32Array(N),chr=[],pc=new Float32Array(12);
  const pcOf=new Int8Array(N/2).fill(-1);for(let k=5;k<N/2;k++){const q=k*fs/N;if(q>120&&q<2200)pcOf[k]=((Math.round(12*Math.log2(q/440))%12)+12)%12;}
  for(let t=0;t<F;t++){for(let i=0;i<N;i++){re[i]=y[t*hop+i]*w[i];im[i]=0;}ft(re,im);let a=0,l=0,m=0;pc.fill(0);for(let b=0;b<B;b++){let e=0;for(let k=ed[b];k<Math.max(ed[b]+1,ed[b+1]);k++){const p=re[k]*re[k]+im[k]*im[k];e+=p;if(pcOf[k]>=0)pc[pcOf[k]]+=Math.sqrt(p);}const v=Math.log(1+e*40),d=v-pv[b];if(d>0&&t){a+=d;const hz=ed[b]*fs/N;if(hz<140)l+=d;else if(hz>250&&hz<5000)m+=d;}pv[b]=v;}all[t]=a;low[t]=l;mid[t]=m;chr.push(Float32Array.from(pc));if(cb&&t%500===0)cb(t/F);}
  const flat=e=>{const o=new Float32Array(F),R=Math.round(fps*.8);let s=0;const p=new Float64Array(F+1);for(let i=0;i<F;i++)p[i+1]=p[i]+e[i];for(let i=0;i<F;i++){const a=Math.max(0,i-R),b=Math.min(F,i+R);o[i]=Math.max(0,e[i]-(p[b]-p[a])/(b-a));s+=o[i]*o[i];}const g=1/Math.sqrt(s/F+1e-9);for(let i=0;i<F;i++)o[i]*=g;return o;};
  return {fps,F,all:flat(all),low:flat(low),mid:flat(mid),chr,lead:N/2/fs};}
function comb(e,F,fps,hz,w){let s=0;for(let h=0;h<w.length;h++){if(!w[h])continue;const k=2*Math.PI*hz*(h+1)/fps;let a=0,b=0,c=1,d=0;const cs=Math.cos(k),sn=Math.sin(k);for(let i=0;i<F;i++){a+=e[i]*c;b+=e[i]*d;const t=c*cs-d*sn;d=c*sn+d*cs;c=t;if((i&1023)===1023){const q=1/Math.hypot(c,d);c*=q;d*=q;}}s+=w[h]*Math.hypot(a,b);}return s/F;}
function analyse(x,sr,cb){const f=features(x,sr,cb),{fps,F,all}=f;
  // autocorrelation gives the pulse; several multiples must agree
  const mx=Math.min(F-1,Math.round(fps*8.5)),ac=new Float32Array(mx+2);for(let l=1;l<=mx;l++){let s=0;for(let i=0;i+l<F;i++)s+=all[i]*all[i+l];ac[l]=s/(F-l);}
  const at=l=>{const i=Math.floor(l),u=l-i;return i+1<=mx?ac[i]*(1-u)+ac[i+1]*u:0;},C=[];for(let b=55;b<=205;b+=.25){const p=fps*60/b;let s=0,w=0;for(const [k,g] of [[1,1],[2,1],[4,1.4],[8,.8],[.5,.5],[.25,.35],[3,.15]]){if(p*k<=mx){const r=Math.max(1,p*k*.004);s+=g*Math.max(at(p*k),at(p*k-r),at(p*k+r));w+=g;}}const pr=Math.exp(-.5*Math.pow(Math.log2(b/112)/.75,2));C.push({b,s:s/w*(.35+.65*pr)});}
  C.sort((a,b)=>b.s-a.s);let best=C[0].b;
  const W=[1,.8,0,.8,0,0,0,.35];let bv=-1,bb=best;for(let b=best*.985;b<=best*1.015;b+=.05){const v=comb(all,F,fps,b/60,W);if(v>bv){bv=v;bb=b;}}for(const st of [.01,.002]){const c=bb;for(let b=c-st*6;b<=c+st*6;b+=st){const v=comb(all,F,fps,b/60,W);if(v>bv){bv=v;bb=b;}}}
  let bpm=bb;const tol=Math.max(.035,3.5/(F/fps));for(const g of [1,2]){const r=Math.round(bpm*g)/g;if(Math.abs(r-bpm)<tol){bpm=r;break;}}
  // where the beats fall, then which beat is the "one"
  const p=fps*60/bpm,R=48,fo=new Float32Array(R);for(let i=0;i<F;i++){const u=(i/p)%1;fo[Math.floor(u*R)]+=.4*all[i]+2.2*f.low[i]+.9*f.mid[i];}let ph=0,pv=-1;for(let k=0;k<R;k++){const v=fo[k]+.6*(fo[(k+1)%R]+fo[(k+R-1)%R]);if(v>pv){pv=v;ph=k;}}
  {let a=0,b=0;for(let d=-2;d<=2;d++){const v=fo[(ph+d+R)%R];a+=v*d;b+=v;}ph+=a/(b+1e-9)+.5;}const b0=ph/R*p;
  const nb=Math.floor((F-b0-4)/p),lo=[0,0,0,0],mi=[0,0,0,0],ch=[0,0,0,0],P=(e,i)=>{let m=0;for(let k=Math.max(0,Math.round(i)-3);k<=Math.min(F-1,Math.round(i)+3);k++)m=Math.max(m,e[k]);return m;};let prev=null,on=0,al=0;for(let i=0;i<F;i++)al+=all[i];
  for(let k=0;k<nb;k++){const i=b0+k*p;lo[k%4]+=P(f.low,i);mi[k%4]+=P(f.mid,i);const c=new Float32Array(12);for(let q=Math.round(i+p*.1);q<i+p*.9&&q<F;q++)for(let z=0;z<12;z++)c[z]+=f.chr[q][z];let nr=0;for(const v of c)nr+=v*v;nr=Math.sqrt(nr)+1e-6;for(let z=0;z<12;z++)c[z]/=nr;if(prev){let d=0;for(let z=0;z<12;z++)d+=Math.abs(c[z]-prev[z]);ch[k%4]+=d;}prev=c;}
  const nm=a=>{const m=(a[0]+a[1]+a[2]+a[3])/4+1e-6;return a.map(v=>v/m);},Lo=nm(lo),Mi=nm(mi),Ch=nm(ch);let d0=0,dv=-1e9;for(let k=0;k<4;k++){const v=1.1*Lo[k]+.25*Lo[(k+2)%4]-.35*Lo[(k+1)%4]-.35*Lo[(k+3)%4]-.35*Mi[k]+.25*(Mi[(k+1)%4]+Mi[(k+3)%4])+.3*Mi[(k+2)%4]+1.8*Ch[k];if(v>dv){dv=v;d0=k;}}
  let off=(b0+d0*p)/fps+f.lead*.55;const bar=240/bpm;while(off-bar>=-.02)off-=bar;if(off<0)off=0;
  // beats are nearly always exported from the first bar: if the very first sound sits on the grid, that is the "one"
  let mxE=0;const D=Math.round(sr/200),eN=Math.floor(x.length/D),en=new Float32Array(eN);for(let i=0;i<eN;i++){let m=0;for(let k=i*D;k<i*D+D;k++)m=Math.max(m,Math.abs(x[k]));en[i]=m;if(m>mxE)mxE=m;}let t0=0;while(t0<eN&&en[t0]<mxE*.02)t0++;t0*=.005;
  const hb=30/bpm,h=(t0-off)/hb,near=Math.abs(h-Math.round(h))*hb;if(t0<30&&near<.045){off=off+Math.round(h)*hb;while(off-bar>=-.02)off-=bar;while(off<-.02)off+=bar;if(off<0)off=0;}
  return {bpm:+bpm.toFixed(3),raw:bb,offset:off,strength:bv};}
const api={analyse};if(typeof module!=='undefined')module.exports=api;root.Beat=api;
})(typeof self!=='undefined'?self:globalThis);
