/* Visuals for the Rove launch film. All benchmark values come from the log.
   Footage is sampled at the last available exposure at or before each time. */
'use strict';
const W = 1920, H = 1080;
const filmCanvas = document.getElementById('screen');
const pen = filmCanvas.getContext('2d',{alpha:false,willReadFrequently:true});
const milk='#f8f6f1', navy='#122340', blue='#1053c3', sea='#8ddcff', coral='#ff9871', faded='#485973';
const clamp=x=>Math.max(0,Math.min(x,1));
const ramp=(t,a,b)=>clamp((t-a)/(b-a));
const ease=t=>1-(1-clamp(t))**4;
const enter=(t,a,b)=>ease(ramp(t,a,b));
const smooth=t=>.5-.5*Math.cos(clamp(t)*Math.PI);
const mix=(from,to,p)=>from+(to-from)*p;
const sr=(t,a,b)=>smooth(ramp(t,a,b));
const depth=(blur=35,y=16,alpha=.16)=>{pen.shadowColor='rgba(12,27,64,'+alpha+')';pen.shadowBlur=blur;pen.shadowOffsetY=y;};
function push(body){pen.save();body();pen.restore();}
function fade(v,body){if(v>0)push(()=>{pen.globalAlpha*=clamp(v);body();});}
function pose(x,y,s,a,body){push(()=>{pen.translate(x,y);pen.scale(s,s);pen.rotate(a);body();});}
function box(x,y,w,h,r=0,ink) {
    pen.beginPath();pen.roundRect(x,y,w,h,r);
    if(ink){pen.fillStyle=ink;pen.fill();}
}
function rect(x,y,w,h,ink){pen.fillStyle=ink;pen.fillRect(x,y,w,h);}
function dot(x,y,r,ink){pen.beginPath();pen.arc(x,y,r,0,Math.PI*2);pen.fillStyle=ink;pen.fill();}
function line(x1,y1,x2,y2,ink,size=2){
    pen.beginPath();pen.moveTo(x1,y1);pen.lineTo(x2,y2);pen.lineWidth=size;pen.strokeStyle=ink;pen.stroke();
}
function text(value,x,y,size,weight=550,color=navy,align='left',mode='sans',spacing) {
    const serif=mode==='italic';
    const mono=mode==='mono';
    const face=serif?'Georgia':mono?'Menlo':'"Instrument Sans"';
    pen.font=(serif?'italic ':'')+weight+' '+size+'px '+face+', system-ui';
    pen.letterSpacing=(spacing??size*(serif?-.043:mono?-.036:size>65?-.052:-.018))+'px';
    pen.fillStyle=color;
    pen.textAlign=align;
    pen.fillText(value,x,y);
    return pen.measureText(value).width;
}
function grad(x,y,x2,y2,...colors){
    const g=pen.createLinearGradient(x,y,x2,y2);
    colors.forEach((v,i)=>g.addColorStop(i/(colors.length-1),v));
    return g;
}
function accent(x,y,width,t,ink=coral){
    if (t<=0) return;
    push(()=>{
        pen.beginPath();pen.rect(x-12,y-36,(width+24)*clamp(t),95);pen.clip();
        pen.strokeStyle=ink;pen.lineCap='round';pen.lineWidth=7;
        pen.beginPath();pen.moveTo(x,y);pen.quadraticCurveTo(x+width*.52,y-18,x+width,y-4);pen.stroke();
        pen.lineWidth=2;pen.beginPath();pen.moveTo(x+width*.32,y+4);
        pen.quadraticCurveTo(x+width*.72,y-9,x+width*.97,y+5);pen.stroke();
    });
}

const stills={},captures={},images=new Map(),assets='/art/';
let facts,grain,testing;
function image(src){
    if(!images.has(src)){
        const frame=new Image();
        frame.src=src;
        images.set(src,frame.decode().then(()=>frame));
    }
    return images.get(src);
}
function paper(ink=milk){
    rect(0,0,W,H,ink);
    push(()=>{pen.fillStyle=grain;pen.globalAlpha=.065;pen.fillRect(0,0,W,H);});
}
function brand(x,y,d=84,color=navy){
    pen.drawImage(stills.icon,x-d*.104,y-d*.114,d*1.23,d*1.23);
    text('Rove',x+1.23*d,y+d*.77,d*.82,650,color);
}
function top(title,number,tone=navy){
    brand(88,58,51,tone);
    fade(.27,()=>line(296,57,296,109,tone));
    text(title,329,97,36,490,tone);
    if(number)text(number+' / 03',1830,95,28,500,tone,'right','mono');
}
function surface(which,x,y,w,h,r=18,shade=true,anchor=.5){
    const s=Math.max(w/which.width,h/which.height);
    if(shade)push(()=>{depth();box(x+1,y+1,w-2,h-2,r,'#192436');});
    push(()=>{
        box(x,y,w,h,r);pen.clip();
        const sw=w/s,sh=h/s;
        pen.drawImage(which,(which.width-sw)/2,(which.height-sh)*anchor,sw,sh,x,y,w,h);
    });
}
function folder(x,y,scale,opening,showNumber=false) {
    pose(x,y,scale,0,()=>{
        const a=clamp(opening);
        push(()=>{
            depth(58,27,.24);
            const back=new Path2D('M-338 -194 Q-338 -230 -296 -230 H-112 Q-78 -230 -60 -209 L-32 -182 Q-20 -169 10 -169 H300 Q338 -169 338 -123 V184 Q338 226 296 226 H-296 Q-338 226 -338 184 Z');
            pen.fillStyle=grad(0,-232,0,223,'#69caff','#317ee0','#0d3d9d');
            pen.fill(back);
        });
        const tones=['#ced9ee','#f7f3e8','#d1e4fb','#f8f9ff','#ebdcd3','#fffdf7'];
        for(let i=0;i<6;i++) {
            const offset=i/5;
            const angle=[-.155,.144,-.055,.087,-.048,.008][i];
            pose(0,0,1,angle*a,()=>{
                const y=-146+offset*55-(184-offset*52)*a;
                box(-298+5*i,y,596-10*i,336,18,tones[i]);
                line(-225,y+45,-75,y+45,'#8097b7',12);
                line(-225,y+95,225,y+95,'#becde1',7);
                line(-225,y+125,146,y+125,'#becde1',7);
            });
        }
        // The front flap pivots forward while the stack fans out.
        const y=-135+75*a;
        const inset=26*a;
        pen.beginPath();
        pen.moveTo(-338-inset,y+39);pen.quadraticCurveTo(-338-inset,y,-298-inset,y);
        pen.lineTo(298+inset,y);pen.quadraticCurveTo(338+inset,y,338+inset,y+39);
        pen.lineTo(338,188);pen.quadraticCurveTo(335,226,296,226);pen.lineTo(-296,226);
        pen.quadraticCurveTo(-335,226,-338,188);pen.closePath();
        pen.fillStyle=grad(0,y,0,229,'#8ee2ff','#55bdfa','#3497f6');pen.fill();
        pen.lineWidth=3;pen.strokeStyle='#ffffff7a';pen.stroke();
        if(showNumber){
            text('50,000',0,y+142,120,610,navy,'center');
            text('files',0,y+210,48,500,navy,'center');
        }
    });
}
function tag(value,x,y,width,ink=navy,tone=milk,size=44){
    box(x,y,width,92,16,ink);
    text(value,x+width/2,y+61,size,600,tone,'center','sans',-1.6);
}

function cover(share) {
    paper();
    if(share){
        // Original social preview, designed for the 1200 x 630 crop.
        rect(0,0,W,H,grad(0,0,500,1070,'#e7f2ff','#f9f8f1','#ffe4cd'));
        brand(108,96,123);
        text('Find it.',100,464,187,620);
        text('Keep your',100,628,157,590);
        text('place.',100,796,171,450,blue,'left','italic');
        accent(118,829,394,1);
        text('A file manager for Mac',108,936,52,510,faded);
        push(()=>{
            pen.drawImage(stills.coast,930,0,2675,1020);
            rect(930,0,155,1020,grad(930,0,1085,0,'#f9f8f1','#f9f8f100'));
            depth(76,24,.35);
            pen.drawImage(stills.split,954,145,1160,739);
        });
    } else {
        paper(grad(0,0,1760,950,'#d7eaff','#f8f7f0','#ffe2c4'));
        brand(106,94,83);
        text('Finder',95,425,184,640);
        text('vs.',666,425,135,420,blue,'left','italic');
        text('Rove',95,604,192,640);
        accent(106,646,417,1);
        text('One folder. Two opens.',105,781,64,510);
        text('A 44-second experiment on one Mac.',108,861,42,480,faded);
        pose(1418,552,1.08,-.09,()=>folder(0,0,1,1,true));
    }
}
async function loadCapture(key,path){
    const res=await fetch('/'+path+'/manifest.json');
    if(!res.ok)throw Error('Missing capture '+path);
    const m=await res.json();
    if(!m.frames.length)throw Error('No frames');
    if(m.frames.some((f,i)=>i && m.frames[i-1].ms>f.ms))throw Error('Capture out of order');
    captures[key]={...m,path:'/'+path+'/'};
}
async function shot(key,ms){
    const sample=captures[key];
    if(!sample){
        if(!testing)throw Error('Unloaded source '+key);
        return stills.split;
    }
    const selected=sample.frames.findLast(f=>f.ms<=ms) || sample.frames[0];
    const url=sample.path+selected.file;
    const frame=await image(url);
    if(sample.shown && sample.shown!==url)images.delete(sample.shown);
    sample.shown=url;
    return frame;
}


function intro(t) {
    paper(grad(0,0,1800,1020,'#e1efff','#f8f6f1','#ffe6cc'));
    top('The folder test','01');
    const on=enter(t,.02,.78);
    const numerals='50,000';
    const widths=[185,188,77,188,188,182];
    const step=.994;
    let x=108;
    for(let i=0;i<numerals.length;i++){
        const f=enter(t,.02+i*.062,.57+i*.062);
        fade(f,()=>text(numerals[i],x,508+(1-f)*112,298,620,navy,'left','sans',-9));
        x+=step*widths[i];
    }
    const p=enter(t,.67,1.31);
    fade(p,()=>text('files',108,744+(1-p)*53,246,440,blue,'left','italic'));
    accent(129,780,354,enter(t,1.06,1.6));
    const q=enter(t,1.35,1.86);
    fade(q,()=>text('Same folder. Same Mac.',123,905+(1-q)*25,51,490,faded));
    pose(1524,573+(1-on)*112,.825+on*.032,-.09+(1-on)*.18,()=>folder(0,0,1,enter(t,.35,1.5)));
}
function panel(frame,x,y,w,h,title,marker='#4782DE',anchor=0) {
    push(()=>{depth(42,14,.19);box(x,y,w,h+90,22,'#1A2130');});
    dot(x+48,y+44,10,marker);
    text(title,x+82,y+61,48,580,'#fff');
    surface(frame,x,y+89,w,h,[0,0,22,22],false,anchor);
}
function keypress(center,y,t) {
    const press=sr(t,-.12,-.025)-sr(t,.055,.185);
    pose(center,y,0.58-.04*press,0,()=>{
        box(-110,-53,220,110,24,'#99a5b9');
        box(-110,-62+press*8,220,110,24,press>.45?sea:'#ffffff');
        text('⌘',-22,18+press*8,64,520,navy,'center');
        text('↓',48,14+press*8,65,620,navy,'center');
    });
}
async function walkthrough(t) {
    const again=t>=8.17;
    const finder = await shot(again?'repeatfinder':'firstfinder',(t-(again?9.47:3.37))*1000);
    const rove = await shot(again?'repeatrove':'firstrove',(t-(again?9.47:5.09))*1000);
    paper(again?'#e7f2ff':milk);
    top(again?'Open the folder again':'Open the folder', '01');
    const f=enter(t,2.52,2.99);
    const r=enter(t,4.14,4.63);
    fade(f,()=>panel(finder,150-(1-f)*90,182,740,606,'Finder',coral));
    if(r>0)fade(r,()=>panel(rove,1030+(1-r)*90,182,740,606,'Rove',sea));
    const at=t-(again?9.47:r>.5?5.09:3.37);
    if(!again){
        fade(1-r,()=>{
            folder(1386,457,.65,.42,true);
            text('50,000 generated files',1386,760,51,520,navy,'center');
        });
    }
    if (t<6.12 || again) keypress(960,again?574:592,at);
    if(t>=6.12 && !again) {
        const a=enter(t,6.12,6.46);
        fade(a,()=>pen.drawImage(stills.icon,879,482+(1-a)*58,162,162));
    }
    const label=again?'Real time     /     Separate recordings aligned to ⌘↓':'Real time     /     Recorded separately with 50,000 sample files';
    text(label,960,934,37,500,faded,'center');
}
function dots(t) {
    paper(navy);
    top('Repeat opens', '02','#fff');
    const f=enter(t,10.94,11.44);
    const d=enter(t,11.36,12.58);
    fade(f,()=>{
        text('20',909,682+(1-f)*72,510,590,'#fff','right');
        text('opens',961,637+(1-f)*72,214,420,sea,'left','italic');
    });
    for(let i=0;i<20;i++) {
        const s=enter(d,i/20,i/20+.14);
        if(s>0)dot(198+i*80,855,13*s,i%2===0?sea:coral);
    }
}
function chart(t,compact=false) {
    const x0=365,x1=1645;
    const y0=455,y1=715;
    const cap=400;
    const proj=ms=>x0+(x1-x0)*ms/cap;
    paper(navy);
    top(compact?'50,000 files · Inspector open':'Repeat opens', compact?null:'02','#fff');
    text('How long until the files appear?',93,259,92,580,'#fff');
    for(let ms=0;ms<=cap;ms+=100){
        const x=proj(ms);
        line(x,343,x,825,ms===0?'#99abc8':'#3e4c67',2);
        text(ms+' ms',x,877,32,500,'#cbd7ec','center','mono');
    }
    for(const [name,y,tone,start] of [['finder',y0,coral,13.09],['rove',y1,sea,15.92]]) {
        const s=compact?1:enter(t,start,start+.56);
        if(s<=0)continue;
        const stats=facts[name], end=proj(stats.median);
        fade(s,()=>{
            text(name==='rove'?'Rove':'Finder',94,y+24,62,590,'#fff');
            const left=mix(x0,end,s);
            rect(x0,y-54,Math.max(1,left-x0),108,tone);
            const right=left+36;
            text(stats.median.toFixed(2),right,y+26,82,600,'#fff');
            const w=pen.measureText(stats.median.toFixed(2)).width;
            text('ms',right+w+16,y+25,46,490,'#cad7ed');
            if(!compact){
                const fadeIn=enter(t,17.73,18.12);
                fade(fadeIn,()=>{
                    stats.opens.forEach((v,i)=>{
                        const p=enter(t,17.68+.021*i,18.1+.021*i);
                        if(p>0)dot(proj(v),y+90+12*(i%3),5*p,tone);
                    });
                });
            }
        });
    }
    text('Median of 20 repeat opens per app   ·   One Mac   ·   50,000 generated files   ·   Rove build '+facts.build,95,963,33,500,'#d4e0f6');
}
function explanation(t){
    paper();
    top('What changes?', '02');
    const d=enter(t,20.12,20.71);
    const select=enter(t,22,22.58);
    const cached=enter(t,23.72,24.22);
    const tip=t<22.19?'Select a folder.':t<23.78?'Read ahead.':'Reuse the list.';
    const sub=t<22.19?'With the inspector open':t<23.78?'In the background':'When you open it again';
    fade(d,()=>{
        text(tip,98,419,113,620);
        text(sub,104,519,54,480,faded);
        accent(109,578,640,d);
        text('Rove can preload selected local folders.',102,784,43,500,navy);
        text('Results vary with storage and cache state.',102,847,40,480,faded);
    });
    const sx=1360;
    push(()=>{
        depth(42,22,.13);
        box(sx-396,212,792,665,38,'#fff');
    });
    push(()=>{
        box(sx-396,212,792,665,38);pen.clip();
        // An explanatory diagram, visually distinct from the captured windows.

        rect(sx-396,212,792,90,'#e4edf9');
        text('Records50000',sx-286,273,48,550);
        if(select>0)fade(select,()=>rect(sx-396,212,792,90,'#186adb'));
        folder(sx-340,258,.097,.2);
        fade(select,()=>text('Records50000',sx-286,273,48,550,'#fff'));
        for(let i=0;i<7;i++){
            const p=enter(t,22.28+i*.1,22.82+i*.1);
            const y=346+75*i;
            line(sx-311,y+38,sx+322,y+38,'#e3e7ec',1.8);
            fade(p,()=>{
                dot(sx-314,y,12,cached>.45?blue:'#b2c7ee');
                rect(sx-261,y-8,[420,325,461,387,349,433,350][i]*p,16,'#a5bad9');
                if(cached>0)fade(cached,()=>rect(sx-261,y-8,[420,325,461,387,349,433,350][i]*cached,16,blue));
            });
        }
        if(select===0)folder(sx,583,.45,.44,true);
    });
    if(cached>.02)fade(cached,()=>pose(1540,755+(1-cached)*30,.96,-.079,()=>{
        push(()=>{depth(22,6);box(-168,-58,336,116,22,coral);});
        text('Cached',0,22,68,580,navy,'center');
    }));
}
function endCard(t) {
    const on=enter(t,38.94,39.73);
    paper(grad(0,0,0,410,'#ebf3ff','#c6dbee'));
    const img=stills.welcome;
    const height=img.height*W/img.width;
    pen.drawImage(img,0,H-height,W,height);
    rect(0,H-height-4,W,195,grad(0,H-height-4,0,H-height+190,'#c6dbee','#c6dbee00'));
    fade(on,()=>{
        text('Try Rove.',960,211+(1-on)*65,168,610,navy,'center');
        text('zcuric.github.io/Rove',960,317+(1-on)*53,65,510,navy,'center','sans',-1.6);
    });
}


function event(name,index=0) {
    const reel=captures.workflow;
    if(!reel && testing)return 0;
    const mark=reel.events.filter(e=>e.event===name)[index];
    if(!mark)throw Error('Missing workflow marker '+name);
    return mark.ms;
}
async function workflow(t,tour=false) {
    // Trim holds between shortcuts. This section demonstrates the sequence,
    // never a stopwatch or a comparative timing measurement.
    const cues=[
        [27.64, '⌘F', '⌘F', 'Search this folder.'],
        [30.07, '↓', '↓', 'Choose a result.'],
        [31.49, 'Space · Show preview', 'Space', 'Preview it.'],
        [33.82, 'Space · Close preview', 'Space', 'Close the preview.'],
        [34.89, 'Escape', 'Esc', 'Clear the search.'],
        [36.24, 'Original selection restored', '', 'Back in place.'],
    ];
    let i=cues.findLastIndex(([at])=>t>=at);
    let at = i<0 ? 26.4 : cues[i][0];
    let key = i<0 ? '' : cues[i][2];
    let headline = i<0 ? 'Start here.' : cues[i][3];
    let sample;
    if(tour){
        sample=1000*t;
        const track=[
            ['⌘F','⌘F','Search the current folder.'],
            ['↓','↓','Select the file.'],
            ['Space · Show preview','Space','Read the Markdown.'],
            ['Space · Close preview','Space','Close the preview.'],
            ['Escape','Esc','Return to the original file.'],
            ['↑','↑','Select the photo folder.'],
            ['⌃W','⌃W','Open pane commands.'],
            ['V · Split right','V','Split the tab.'],
            ['↓','↓','Select the photo.',1],
            ['Space · Photo viewer','Space','Open the photo.']
        ];
        const chosen=track.findLast(c=>sample>=event(c[0],c[3]));
        if(chosen){at=event(chosen[0],chosen[3])/1000;key=chosen[1];headline=chosen[2];}
    }else{
        const edits=[[26.36, Math.max(0,event('⌘F')-920)], ...cues.map(([when,marker])=>[when,event(marker)])];
        // Freeze the last image during pauses, without anticipating a key.
        const left=edits[i+1],right=edits[i+2];
        sample=left[1]+(t-left[0])*1000;
        if(right) sample=Math.min(sample,right[1]-1);
    }
    const frame=await shot('workflow',sample);
    paper(grad(0,0,1800,1020,'#e1efff','#f9f8f6','#ffe9da'));
    if(!tour)top('Find it. Keep your place.','03');
    else brand(84,58,66);
    const step=enter(t,at,at+.24);
    const titleX=105;
    if(tour){
        const scale=Math.min(1390/frame.width,884/frame.height);
        const w=frame.width*scale,h=frame.height*scale;
        surface(frame,(W-w)/2,126,w,h,32,true);
        text(headline,961,91,51,580,navy,'center');
        if(key)tag(key,1616,29,206,navy,milk,39);
    }else{
        const focal=sr(t,26.67,28.57)-sr(t,31.23,31.63)+sr(t,34.02,34.36)-sr(t,38.27,38.97);
        const zoom=1+.205*focal;
        const w=1240*zoom, h=1240/frame.width*frame.height*zoom;
        surface(frame,609,178-76*focal,w,h,28,true);
        const lines= i===0 ? ['Search','this folder.'] : i===1 ? ['Choose','a result.'] : i===2 ? ['Preview','it.'] :
            i===3 ? ['Close the','preview.'] : i===4 ? ['Clear the','search.'] : i===5 ? ['Back in','place.'] : ['Start','here.'];
        fade(.48+.52*step,()=>{
            text(lines[0],titleX,405+20*(1-step),85,610);
            text(lines[1],titleX,498+20*(1-step),85,500,blue,'left','italic');
        });
        if(key) {
            const press=sr(t,at,at+.05)-sr(t,at+.08,at+.2);
            pose(titleX,578+4*press,1-.015*press,0,()=>tag(key,0,0,key==='Space'?204:145,navy,milk,53));
        }
        if(i===5||i===-1){
            accent(titleX,550,309,step);
            text('Chart of Vis.md',titleX,646,46,540);
        }
        if(i===0){
            const typed=[...'field'].filter(c=>sample>=event(c)).join('');
            text(typed,titleX,781,62,490,navy,'left','mono');
        }
    }
}
async function story(t) {
    if(t<2.54)intro(t);
    else if(t<10.96)await walkthrough(t);
    else if(t<13.09)dots(t);
    else if(t<20.19)chart(t);
    else if(t<26.42)explanation(t);
    else if(t<38.99)await workflow(t);
    else endCard(t);
}

async function lookupClip(t) {
    // Keep both name columns in full, including Finder’s interim selection
    // near the top and the eventual target near the bottom.
    if(t>=5.2){
        paper(navy);
        brand(72,81,75,'#ffffff');
        text('One filename.',67,365,136,630,'#fff');
        text('Two ways',67,510,132,480,sea,'left','italic');
        text('to find it.',67,647,132,480,sea,'left','italic');
        text('Finder selects the row.',72,775,52,510,'#d7e9fc');
        text('Rove filters the list.',72,839,52,510,'#d7e9fc');
        text('zcuric.github.io/Rove',73,991,45,550,sea);
        return;
    }
    const ms=(t-.98)*1000;
    paper();
    brand(40,24,46);
    text('Find one file in 50,000.',1040,65,57,595,navy,'right');
    for(const [which,x,name,ink] of [['finder',40,'Finder',coral],['rove',552,'Rove',sea]]){
        const frame=await shot('lookup'+which,ms);
        const boxW=488, boxH=855, y=105, bar=59;
        const scale=Math.min(boxW/frame.width,boxH/frame.height);
        const w=frame.width*scale,h=frame.height*scale;
        push(()=>{depth(24,7,.14);box(x,y,boxW,bar+boxH,14,'#1a2130');});
        dot(x+22,y+29,6,ink);
        text(name,x+42,y+41,32,570,'#fff');
        const reel=captures['lookup'+which];
        const letters=(reel?.keys??[]).filter(f=>f.ms<=ms).map(f=>f.key).join('');
        text(letters+(ms>=0&&ms<920?'│':''),x+boxW-15,y+39,30,520,ink,'right','mono');
        pen.drawImage(frame,x+(boxW-w)/2,y+bar+(boxH-h)/2,w,h);
    }
    text('Rove build 31    ·    Separate runs aligned by first key    ·    Real time',540,1062,27,520,faded,'center');
}
async function openingClip(t) {
    if(t>=7.25){
        chart(20,true);
        text('zcuric.github.io/Rove',1830,104,34,550,sea,'right');
        return;
    }
    const repeated=t>=3.65;
    const actionName=repeated?'repeat':'first';
    const ms=(t-(repeated?4.56:.98))*1000;
    const finder=await shot(actionName+'finder',ms);
    const rove=await shot(actionName+'rove',ms);
    paper(repeated?'#e7f2ff':milk);
    text('50,000 files',98,118,92,600);
    text(repeated?'Open again':'First open',1815,115,67,500,blue,'right','italic');
    panel(finder,96,189,840,637,'Finder',coral);
    panel(rove,984,189,840,637,'Rove',sea);
    tag('⌘↓',95,948,168,ms>=0&&ms<240?blue:navy,'#fff',52);
    text(repeated?'Repeat open':'First open',292,1007,44,560);
    text('Separate runs aligned by first key   ·   Real time   ·   Sample files',1820,1007,34,480,faded,'right');
}

window.start=async function(mode,data){
    facts=data;testing=mode==='proof';
    const stock={icon:'rove-512.png',coast:'vis.jpg',welcome:'rove-coast.jpg',split:'split.png'};
    await Promise.all(Object.entries(stock).map(async ([name,file])=>{stills[name]=await image(assets+file);}));
    await Promise.all([450,520,600,700].map(n=>document.fonts.load(n+' 128px "Instrument Sans"')));
    await document.fonts.ready;
    const tile=document.createElement('canvas');tile.width=256;tile.height=256;
    const g=tile.getContext('2d'),pattern=g.createImageData(256,256);
    let seed=38127;
    for(let i=0;i<pattern.data.length;i+=4){
        seed=(Math.imul(seed,1664525)+1013904223)>>>0;
        const n=seed>>>25;
        pattern.data.set([n,n,n,255],i);
    }
    g.putImageData(pattern,0,0);
    grain=pen.createPattern(tile,'repeat');
    const requests=[];
    if(['movie','proof','opening'].includes(mode)) {
        for(const round of ['first','repeat']) for(const name of ['finder','rove']){
            requests.push(loadCapture(round+name,'open/'+round+'/'+name));
        }
    }
    if(['lookup','proof'].includes(mode)){
        for(const name of ['finder','rove']) requests.push(loadCapture('lookup'+name,'lookup/'+name));
    }
    if(['movie','proof','tour'].includes(mode)) requests.push(loadCapture('workflow','workflow'));
    if(testing) await Promise.allSettled(requests);else await Promise.all(requests);
    return mode==='movie'?44:mode==='opening'?11.65:mode==='lookup'?8.55:
        mode==='tour'?captures.workflow.duration:0;
};
window.paint=async function(mode,t,jpg){
    const share=mode==='share';
    const width=share?1200:mode==='lookup'?1080:W;
    if(filmCanvas.width!==width){
        filmCanvas.width=width;filmCanvas.height=share?630:H;
    }
    pen.setTransform(share?.625:1,0,0,share?.625:1,0,0);
    pen.imageSmoothingQuality='high';
    if(mode==='share'||mode==='poster')cover(share);
    else if(mode==='movie')await story(t);
    else if(mode==='tour')await workflow(t,true);
    else if(mode==='lookup')await lookupClip(t);
    else await openingClip(t);
    return filmCanvas.toDataURL(jpg?'image/jpeg':'image/png',.947).split(',')[1];
};
