// Isolated Chrome QA, staging server bound to localhost. Diagnostic artifacts stay out of site/.
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const assert = require('node:assert/strict');
// Run at the repository root with Node, Chrome, puppeteer-core and axe-core.
// node script/verify_site.cjs [--public]
const local = process.env.ROVE_CHROME_LIB;
const pupe = require(local ? path.join(local, 'puppeteer-core') : 'puppeteer-core');
assert(process.argv.length===2 || (process.argv.length===3 && process.argv[2]==='--public'));
// Check the public build number and all download links against the README.
// The packaged app can be ahead of the website during development.
const readme = fs.readFileSync('README.md', 'utf8');
const release = 'https://github.com/zcuric/Rove/releases/';
const build = readme.match(/^\*\*Build (\d+)\*\*/m)?.[1];
const version = readme.match(/^git clone --branch v([0-9]+\.[0-9]+\.[0-9]+-beta)\.\d+ /m)?.[1];
assert(build && version, 'Missing public beta build or source tag');
const tag = 'v' + version + '.' + build;
const download = release + 'download/' + tag + '/';
const zip = download + 'Rove-' + version + '-macOS.zip';
const downloads = [zip, download + 'SHA256SUMS', release + 'tag/' + tag];
assert(readme.includes('git clone --branch ' + tag + ' '));
const header = readme.split('\n## Install')[0];
const linked = Array.from(header.matchAll(/\]\((https:\/\/github\.com\/zcuric\/Rove\/releases\/[^)]+)\)/g), m => m[1]);
assert.deepEqual(linked.sort(), [...downloads].sort(), 'Mismatched README download links');
const types = {'.mp4':'video/mp4','.vtt':'text/vtt','.txt':'text/plain','.html':'text/html','.js':'text/javascript','.css':'text/css','.png':'image/png','.jpg':'image/jpeg','.woff2':'font/woff2'};
const root = path.resolve('site');
const results = path.resolve('.build/SiteChecks');
fs.mkdirSync(results,{recursive:true});
const out = fs.mkdtempSync(path.join(results,'run-'));
console.log('QA screenshots',out);
const svr = http.createServer((req,res) => {
 let key;
 try { key=decodeURI(new URL(req.url,'http://127.0.0.1').pathname); }
 catch { res.writeHead(400);res.end();return; }
 let file=path.resolve(root,key === '/Rove/' ? 'index.html':key.slice('/Rove/'.length));
 if (key.includes('\0') || !key.startsWith('/Rove/') || !file.startsWith(root+'/') || key.includes('..')) {
    res.writeHead(key==='/favicon.ico'?204:404);res.end();return;
 }
 if (!fs.existsSync(file) || !fs.statSync(file).isFile() || !fs.realpathSync(file).startsWith(root+'/')) {res.writeHead(404);res.end();return;}
 let data=fs.readFileSync(file);
 const headers = {'Content-Type':types[path.extname(file)] || 'application/octet-stream','Cache-Control':'no-store','Accept-Ranges':'bytes'};
 const range=(req.headers.range||'').match(/^bytes=(\d+)-(\d*)$/);
 if (range) {
   const a=Number(range[1]), b=range[2]?Number(range[2]):data.length-1;
   headers['Content-Range']='bytes '+a+'-'+b+'/'+data.length;
   data=data.subarray(a,b+1);
 }
 res.writeHead(range?206:200,{...headers,'Content-Length':data.length});
 res.end(data);
});
async function pageTests(page) {
 const errors=[];
 page.on('pageerror', e=>errors.push(String(e)));
 page.on('response', r=>{if(r.status()>=400)errors.push([r.status(),r.url()])});
 const url=process.argv[2]==='--public' ? 'https://zcuric.github.io/Rove/' : 'http://127.0.0.1:'+svr.address().port+'/Rove/';
 const sizes=(process.env.ROVE_WIDTHS||'1440,1280,1024,870,768,690,680,600,430,393,375,320').split(',').map(Number);
 await page.emulateMediaFeatures([{name:'prefers-reduced-motion',value:'reduce'}]);
 const axe = fs.readFileSync(local ? path.join(local,'axe-core','axe.min.js') : require.resolve('axe-core/axe.min.js'),'utf8');
 for(const width of sizes) {
    await page.setViewport({width, height:width<700?844:920, deviceScaleFactor:1});
    await page.goto(url,{waitUntil:'load',timeout:33000});
    await page.evaluate(async () => {await document.fonts.ready; await Promise.all([...document.images].map(x=>{x.loading='eager';return x.decode()}))});
    const releaseLinks = await page.$$eval('a[href]', (anchors, base) =>
      anchors.map(a => a.href).filter(href => href.startsWith(base)), release);
    const ctas = await page.$$eval('a[download]', anchors => anchors.map(a => a.href));
    assert.deepEqual(ctas, [zip, zip], 'Both download buttons should open the release ZIP');
    assert((await page.$eval('.compat', el => el.innerText)).includes('Notarized by Apple'));
    assert((await page.$eval('#download-mac .notice', el => el.innerText)).includes('Castel Code d.o.o.'));
    assert.deepEqual(releaseLinks.sort(), [...downloads, zip].sort(), 'Release links differ from README');
    assert((await page.$eval('body', body => body.innerText)).includes(version.replace('-', ' ') + ' · Build ' + build + ' ·'));
    const dim = await page.evaluate(()=>{
      const body=document.body, w=innerWidth;
      const truncate=[...document.querySelectorAll('h1,h2,.actions a,.demo-foot button,.demo-search,.bench-controls button,.bar,.key-table dd,.button,.feature-nav button')].filter(e=>e.clientWidth+3<e.scrollWidth).map(e=>e.textContent.slice(0,20));
      return [body.scrollWidth-w,document.documentElement.scrollWidth-w,truncate.join(','),Math.round(document.querySelector('.showcase').getBoundingClientRect().bottom)];
    });
    console.log(width,...dim);
    if(dim[0]>0||dim[1]>0||dim[2]) errors.push([width,dim]);
    if([1440,1024,768,690,393,320].includes(width)) {
       await page.screenshot({path:path.join(out,'hero'+width+'.jpg'),quality:90});
       if(width===1440||width===393) await page.screenshot({path:path.join(out,'full'+width+'.jpg'),fullPage:true,quality:88});
    }
    const sel = s=>page.$eval(s,e=>e.textContent);
    const click=async s=>{await page.waitForSelector(s,{visible:true,timeout:2200}); await page.click(s)};
    const active='.active [aria-selected=true]';
    const snap=async (name,tag='.sandbox')=>{if([1440,393,320].includes(width))await (await page.$(tag)).screenshot({path:path.join(out,name+width+'.png')})};
    if(width===1440||width===393) await page.evaluate(axe);
    const checkAccessibility = async (label='') => {
      if(width!==1440 && width!==393) return;
      const issues=await page.evaluate(async ()=>(await axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>[v.id,v.nodes.length,v.nodes.slice(0,5).map(n=>n.target[0]),v.nodes[0].failureSummary]));
      fs.writeFileSync(path.join(out,'a11y'+label+width+'.json'),JSON.stringify(issues,null,2));
      if(issues.length) console.log('axe',label,issues.map(t=>t.slice(0,2)));
      if(issues.length)errors.push(issues.map(t=>t.slice(0,2)));
    };
    await checkAccessibility();
    if(width<=680) {
      await page.focus('.nav-toggle');
      await page.keyboard.press('Enter');
      assert.equal(await page.$eval('#nav',n=>n.hasAttribute('data-open')),true);
      assert.equal(await page.evaluate(()=>document.activeElement.getAttribute('href')),'#demo');
      await page.keyboard.press('Tab');
      assert.equal(await page.evaluate(()=>document.activeElement.getAttribute('href')),'#speed');
      await page.keyboard.press('Escape');
      assert.equal(await page.$eval('#nav',n=>n.hasAttribute('data-open')),false);
      assert.equal(await page.evaluate(()=>document.activeElement.matches('.nav-toggle')),true);
    }
    await snap('demo');
    // The sample tabs keep their own searches in a split and after separation.
    const tab = i => '[data-tab="'+i+'"]';
    const more = i => tab(i)+' .tab-more';
    const openTabMenu = async i => {
      await click(more(i));
      await page.waitForSelector('#tab-menu [role=menuitem]',{visible:true,timeout:1400});
      const fits = await page.$eval('#tab-menu',n=>{
        const m=n.getBoundingClientRect(),b=n.closest('.sandbox').getBoundingClientRect();
        return m.left>=b.left && m.right<=b.right+1 && m.bottom<=b.bottom+1;
      });
      assert.ok(fits,'tab menu outside demo');
    };
    const optionInMenu = async title => {
      const row = await page.$$eval('#tab-menu button',(list,title)=>list.findIndex(n=>n.textContent===title),title);
      assert.ok(row>=0,'Missing tab option '+title);
      await click('#tab-menu button:nth-child('+(row+1)+')');
    };
    const countPanes = () => page.$$eval('.sample-pane',rows=>rows.length);
    // Exercise Chrome's native drag handling on the tab labels themselves.
    // While hovering, both the selected row and the list node must survive.
    if(width === 1440 || width === 393) {
      await page.$eval('.sandbox', n=>n.scrollIntoView({block:'center',behavior:'instant'}));
      const dragBetweenTabs = async (side, cancel=false, from=1) => {
        const row = await page.$(active);
        const boxes = await page.$$eval('.sample-tab', tabs=>tabs.map(n=>{
          const {x,y,width,height}=n.getBoundingClientRect();
          return {x,y,width,height};
        }));
        const source = boxes[from], target = boxes[1-from];
        const move = (r,x,y,steps=1)=>page.mouse.move(r.x+x*r.width,r.y+y*r.height,{steps});
        const point = {top:[.50,.16],bottom:[.50,.82],left:[.18,.5],right:[.83,.5],reorder:[.5,.5]};
        await move(source,.36,.48);
        await page.mouse.down();
        await move(source,from ? .20 : .60,.48,3);
        if(side==='reorder') await page.keyboard.down('Shift');
        await move(target,...point[side],12);
        await page.waitForSelector('.sample-tab[data-drop="'+side+'"]',{timeout:2400});
        assert.equal(await countPanes(),1);
        assert.equal(await page.$eval('.tab-guide',e=>e.dataset.side),side);
        assert.equal(await row.evaluate(n=>n.isConnected && n.getAttribute('aria-selected')==='true'),true);
        await row.dispose();
        if(side==='right' || side==='bottom') await snap('drop-'+side);
        if(cancel) {
          await move(source,.40,.48,4);
          await page.waitForSelector('.tab-guide',{hidden:true,timeout:1400});
        }
        await page.mouse.up();
        if(side==='reorder') await page.keyboard.up('Shift');
        await page.waitForSelector('.tab-guide',{hidden:true,timeout:1400});
        if(cancel || side==='reorder') {
          assert.equal(await countPanes(),1);
          return;
        }
        await page.waitForSelector('.is-split',{timeout:1600});
        assert.equal(await countPanes(),2);
        const first = side==='left'||side==='top';
        const stacked = side==='top'||side==='bottom';
        assert.equal(await page.$eval('.demo-panes',e=>getComputedStyle(e).flexDirection),stacked?'column':'row');
        assert.equal(await page.$eval('.sample-pane.active',n=>n.dataset.pane),first?'0':'1');
        assert.match(await sel('.sample-pane.active .sample-path'),from ? /Shortlist/ : /Trip to Vis/);
        await click('#split-demo');
        assert.equal(await countPanes(),1);
        assert.equal(await page.$eval(tab(from),n=>n.classList.contains('current')),true);
        await click(tab(0)+' button[aria-pressed]');
      };
      await dragBetweenTabs('top',true);
      for(const side of width>680?['right','left','top','bottom']:['top','bottom']) await dragBetweenTabs(side);
      await dragBetweenTabs('top',false,0);
      await dragBetweenTabs('reorder');
      assert.match(await sel(tab(0)),/Shortlist/);
      await click('#restart');
      const clip = await page.$eval('.demo-note a[href$="tab-split.mp4"]', async link => {
        const video = document.createElement('video');
        video.preload='metadata';
        video.muted=true;
        const loaded = new Promise((ok,fail)=>{
          video.onloadedmetadata=()=>ok([video.duration,video.videoWidth,video.videoHeight]);
          video.onerror=()=>fail(new Error('Tab walkthrough failed to load'));
        });
        video.src=link.href;
        return loaded;
      });
      assert.ok(clip[0]>8 && clip[0]<10 && clip[1]>clip[2]);
    }
    await page.type('#query','field');
    await page.click(tab(1)+' button[aria-pressed]',{button:'right'});
    assert.equal(await sel('#tab-menu button'),'New Split View with Current Tab');
    assert.match(await sel(active),/Field notes/);
    await snap('tab-menu');
    await checkAccessibility('tab-menu');
    await page.keyboard.press('Escape');
    assert.equal(await page.$eval('#query',n=>n.value),'field');
    assert.equal(await page.evaluate(()=>document.activeElement.className),'tab-more');
    await page.keyboard.press('Enter');
    await page.keyboard.press('Enter');
    assert.equal(await countPanes(),2);
    assert.match(await sel('.sample-pane.active .sample-path'),/Shortlist/);
    await click('.current button[aria-pressed=false]');
    assert.equal(await page.$eval('#query',n=>n.value),'field');
    await openTabMenu(0);
    await optionInMenu('Swap Panes');
    assert.equal(await page.$eval('.sample-pane.active',n=>n.dataset.pane),'1');
    await openTabMenu(1);
    await optionInMenu('Separate Tabs');
    assert.equal(await countPanes(),1);
    assert.equal(await page.$eval('#query',n=>n.value),'field');
    await openTabMenu(1);
    await optionInMenu('Add Tab to New Group…');
    await page.waitForSelector('#sample-group[open]',{timeout:1000});
    await checkAccessibility('tab-editor');
    await snap('tab-editor','#sample-group');
    await page.keyboard.type('Studio');
    await click('#sample-group input[value=purple]');
    await click('#sample-group button[type=submit]');
    assert.equal(await sel('.group-chip'),'Studio');
    assert.equal(await page.$eval('#demo-title',n=>n.dataset.tint),'purple');
    await openTabMenu(0);
    await optionInMenu('Add Tab to Studio');
    await snap('tab-group');
    await click('.group-chip');
    assert.equal(await page.$$('.sample-tab').then(a=>a.length),1);
    assert.equal(await page.$eval(tab(0),n=>n.classList.contains('current')),true);
    await click('.group-chip');
    if(width>680) {
      await openTabMenu(1);
      await optionInMenu('Stack with Current Tab');
      assert.equal(await countPanes(),2);
      assert.equal(await page.$eval('.demo-panes',e=>getComputedStyle(e).flexDirection),'column');
      await click('#split-demo');
    }
    await openTabMenu(0);
    await optionInMenu('Ungroup');
    assert.equal(await page.$('.group-chip'),null);
    await click('#restart');
    await click('#sample-customize');
    const settings = '#sample-settings', dark = () => page.$eval('.sandbox',n=>n.classList.contains('dark-sample'));
    const fieldName = () => sel('[data-file=field] .fname > span:last-child');
    const option = value => click(settings+' label:has(input[value='+value+'])');
    const rowHeight = () => page.$eval('.sample-file',n=>n.offsetHeight);
    const fits = () => page.$eval(settings,dialog => dialog.open && dialog.scrollWidth<=dialog.clientWidth &&
      [...dialog.querySelectorAll('label,button')].every(n=>n.scrollWidth<=n.clientWidth+1));
    assert.ok(await fits());
    await checkAccessibility('settings');
    await option('dark');
    await option('compact');
    await click('#settings-hidden');
    await click('#settings-extensions');
    assert.ok(await fits());
    await snap('settings',settings);
    await checkAccessibility('settings-dark');
    await click('#sample-settings button');
    assert.ok(await dark());
    assert.equal(await rowHeight(),32);
    assert.equal(await fieldName(),'Field notes');
    assert.equal(await sel('.sample-file[data-file=hidden] .fname > span:last-child'),'.location');
    assert.equal(await page.$eval('[data-do=hidden]',b=>b.getAttribute('aria-pressed')),'true');
    await snap('dark');
    await checkAccessibility('dark');
    await click('[data-do=hidden]');
    assert.equal(await page.$eval('.active [role=listbox]',n=>n.dispatchEvent(new KeyboardEvent('keydown',{key:',',metaKey:true,bubbles:true,cancelable:true}))),false);
    assert.equal(await page.$eval('#settings-hidden',n=>n.checked),false);
    await option('spacious');
    assert.equal(await rowHeight(),48);
    await option('system');
    const media = value => page.emulateMediaFeatures([{name:'prefers-reduced-motion',value:'reduce'},{name:'prefers-color-scheme',value}]);
    for (const scheme of ['light','dark']) {
      await media(scheme);
      await page.waitForFunction(d=>document.querySelector('.sandbox').classList.contains('dark-sample')===d, {timeout:1800}, scheme==='dark');
    }
    await page.keyboard.press('Escape');
    await page.waitForFunction(()=>!document.querySelector('#sample-settings').open && document.activeElement.matches('.active [role=listbox]'),{timeout:1800});
    await page.type('#query','.md');
    assert.match(await sel(active),/Field notes/);
    await click('#restart');
    assert.equal(await dark(),false);
    assert.equal(await rowHeight(),40);
    assert.equal(await fieldName(),'Field notes.md');
    assert.equal(await page.$('[data-file=hidden]'),null);
    await page.emulateMediaFeatures([{name:'prefers-reduced-motion',value:'reduce'}]);
    {
      const openFolder = async id => {
        if(width<=870) await page.select('.compact-folders select',String(id));
        else await click('[data-folder="'+id+'"]');
      };
      await click('[data-do=collect]');
      assert.match(await sel('#demo-info'),/Choose a folder/);
      await openFolder(1);
      await click('[data-do=paste]');
      assert.match(await sel('#demo-info'),/Copied Afterglow\.jpg to Shortlist/);
      assert.match(await sel(active),/Afterglow\.jpg/);
      await click('[data-do=undo]');
      await click('#restart');
      await click('.sample-pane [data-file="field"]');
      await page.keyboard.down('Control');
      await page.keyboard.press('c');
      await page.keyboard.up('Control');
      await openFolder(3);
      await page.keyboard.down('Control');
      await page.keyboard.press('v');
      await page.keyboard.up('Control');
      assert.match(await sel(active),/Field notes/);
      await click('#restart');
      for (const id of [1,3]) {
        await openFolder(id);
        await click('[data-query]');
        assert.match(await sel(active),/Field notes/);
        assert.equal(await page.evaluate(()=>document.activeElement.id),'query');
        await click('#restart');
      }
    }

    await click('#try-picker');
    const chosenHit = '#picker-results [aria-selected=true]';
    const pickerInput = '#picker-query';
    const hitCount = () => page.$$eval('#picker-results [role=option]',rows=>rows.length);
    assert.equal(await page.evaluate(()=>document.activeElement.id),'picker-query');
    assert.equal(await hitCount(),3);
    assert.match(await sel(chosenHit),/Cover ideas\.mdShortlist/);
    await page.keyboard.press('ArrowDown');
    assert.match(await sel(chosenHit),/Cover ideas\.mdNotes/);
    await page.keyboard.press('ArrowDown');
    assert.match(await sel(chosenHit),/Vis cover\.jpgExports/);
    await page.keyboard.press('Space');
    assert.equal(await page.$eval('.picker-peek img',n=>n.alt.includes('folder')),true);
    await snap('picker');
    const clipped=await page.$$eval('.picker-card,.picker-head,.picker-foot,.picker-scope button,#picker-reveal,#picker-results [role=option]',all=>all.filter(e=>e.scrollWidth-e.clientWidth>2).map(e=>e.id || e.className));
    assert.deepEqual(clipped,[]);
    if(width===1440||width===393) {
      const checks=await page.evaluate(async ()=>(await axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>[v.id,v.nodes[0].target[0],v.nodes[0].failureSummary]));
      if (checks.length) errors.push(checks);
    }
    await page.keyboard.press('Enter');
    assert.match(await sel(active),/Vis cover\.jpg/);
    assert.match(await sel('#demo-title'),/Exports/);
    await click('#restart');
    await click('#try-picker');
    await click('.picker-scope [data-scope=here]');
    assert.equal(await hitCount(),0);
    assert.match(await sel('.picker-empty'),/No matches in Trip to Vis/);
    await click('.picker-empty button');
    assert.equal(await hitCount(),3);
    await page.keyboard.press('Escape');
    assert.match(await sel(active),/Afterglow\.jpg/);
    if(width>680) {
      await click('#open-picker');
      assert.equal(await hitCount(),6);
      await page.type(pickerInput,'fld');
      assert.equal(await hitCount(),1);
      await click(chosenHit);
      assert.match(await sel(active),/Field notes/);
      await click('#restart');
    }
    await page.type('#query','print');
    await click('[data-do=wide]');
    assert.equal(await hitCount(),1);
    assert.match(await sel(chosenHit),/Print run\.txtNotes/);
    await click('#picker-close');
    assert.equal(await page.$eval('#query',s=>s.value),'print');
    await click('#restart');
    await click('[data-query]');
    assert.match(await sel(active),/Field notes/);
    await page.keyboard.press('ArrowDown');
    await page.keyboard.press('Space');
    assert.match(await sel('.sample-presentation'),/last ferry/);
    await snap('note');
    await page.keyboard.press('Space');
    await page.keyboard.press('Escape');
    assert.match(await sel(active),/Afterglow\.jpg/);
    await click('#split-demo');
    assert.equal(await page.$$eval('.sample-pane',a=>a.length),2);
    await click('[data-do=copy]');
    assert.match(await sel('[data-pane="1"] [aria-selected=true]'),/Afterglow/);
    await snap('split');
    if(width===1440 || width===393) {
      // A new copy in the other pane has the same filename. Activate only
      // the folder belonging to the chosen row. Leave the split intact.
      await click('#try-picker');
      await page.keyboard.type('afterglow');
      assert.equal(await hitCount(),2);
      await page.keyboard.press('ArrowDown');
      assert.match(await sel(chosenHit),/Shortlist/);
      await page.keyboard.press('Enter');
      assert.match(await sel('.sample-pane.active .sample-path'),/Shortlist/);
      assert.equal(await page.$$eval('.sample-pane',a=>a.length),2);
      await click('[data-pane="0"] [data-do=focus]');
      await click('#try-picker');
      await page.keyboard.type('.location');
      assert.equal(await hitCount(),0);
      const hiddenToggle = () => page.$eval('#picker-query', n=>n.dispatchEvent(new KeyboardEvent('keydown',{key:'.',shiftKey:true,metaKey:true,bubbles:true,cancelable:true})));
      assert.equal(await hiddenToggle(),false);
      assert.equal(await hitCount(),1);
      assert.equal(await hiddenToggle(),false);
      assert.equal(await hitCount(),0);
      await page.keyboard.press('Escape');
      assert.match(await sel(active),/Afterglow\.jpg/);
    }
    await click('[data-do=copy]');
    assert.match(await sel('#demo-info'),/Already in/);
    await click('[data-do=undo]');
    assert.match(await sel('[data-pane="1"] [aria-selected=true]'),/Cover ideas/);
    await click('[data-do=hidden]');
    assert.match(await sel('.sample-pane.active'),/\.location\.json/);
    await click('#shelf-demo');
    await click('[data-pane="1"] [data-do=focus]');
    await click('[data-do=place]');
    assert.match(await sel(active),/Afterglow/);
    await snap('shelf');
    await click('#restart');
    assert.equal(await page.$$eval('.sample-pane',a=>a.length),1);
    await click('#preview');
    await click('[data-do=next]');
    assert.match(await sel('.preview-head'),/Bay/);
    await page.keyboard.press('Escape');
    await click('#query');
    await page.keyboard.type('xxyzz');
    assert.match(await sel('.no-files'),/No matches/);
    await page.keyboard.press('Escape');
    assert.match(await sel(active),/Bay/);
    assert(await page.$$eval('#edition button', buttons => buttons.length === 3 && buttons.every(button => {
      const row = document.createRange();
      row.selectNodeContents(button);
      return row.getClientRects().length === 1 && button.scrollWidth <= button.clientWidth + 1;
    })), 'Build selector clipped or wrapped at ' + width);
    await snap('chart','.bench');
    assert.equal(await page.$eval('#edition [aria-pressed=true]',b=>b.dataset.edition),'39');
    for (const edition of ['39','38','30']) {
      await click('[data-edition="'+edition+'"]');
      assert.equal(await page.$eval('#edition [aria-pressed=true]',b=>b.dataset.edition),edition);
      assert.equal(await page.$eval('#raw-run',a=>a.href),'https://github.com/zcuric/Rove/tree/main/benchmarks/archive/build-'+edition);
      assert.equal(new URL(page.url()).searchParams.get('build'),edition);
      assert((await sel('#bench-build')).includes(edition));
      await click('[data-val="50000"]');
      await page.select('#task','open');
      await page.select('#stat','median');
      await snap('chart-'+edition,'.bench');
      const verdict = await page.evaluate(edition => {
        const expected=Object.values(window.roveRuns[edition].series).flatMap(table=>Object.values(table)).flatMap(group=>group.Rove.map((v,i)=>v/group.Finder[i]));
        return [window.roveRuns[edition].score.wins,Math.max(...expected),document.querySelector('#score').textContent];
      },edition);
      assert(verdict[2].includes(verdict[0]+' of 27'));
      await click('#compare-finder');
      assert.match(await sel('#compare-finder'),/repeat opens/);
      const chosen=await page.evaluate(edition => {
        const row=window.roveRuns[edition].series[document.querySelector('#task').value][document.querySelector('#quantity [aria-pressed=true]').dataset.val];
        const i=['first','median','p95'].indexOf(document.querySelector('#stat').value);
        return row.Rove[i]/row.Finder[i];
      },edition);
      assert(Math.abs(chosen-verdict[1])<.000001);
      await click('#compare-finder');
      assert.match(await sel('#takeaway'),/repeat opens/);
      for (const q of [1000,10000,50000]) {
        await click('[data-val="'+q+'"]');
        for (const op of ['open','lookup','up']) {
          await page.select('#task',op);
          for (const [i,metric] of ['first','median','p95'].entries()) {
            await page.select('#stat',metric);
            const numbers=await page.evaluate((q,op,i,edition)=>{
              const data=window.roveRuns[edition].series[op][q];
              const actual=[...document.querySelectorAll('#bars output')].map(e=>parseFloat(e.textContent.replaceAll(',','')));
              const labels=[...document.querySelectorAll('#bars .bar > span')].map(e=>e.textContent);
              const ratio=parseFloat(document.querySelector('#ratio').textContent.replaceAll(',',''));
              return [actual,Object.values(data).map(row=>row[i]),document.querySelector('#takeaway').textContent,labels,Object.keys(data),ratio];
            },q,op,i,edition);
            assert.equal(numbers[0].length,edition!=='30'||op==='lookup'?2:4);
            assert.deepEqual(numbers[3],numbers[4]);
            for(let n=0;n<numbers[0].length;n++) assert(Math.abs(numbers[0][n]-numbers[1][n])<0.0051);
            const [rove,finder]=numbers[1];
            const ratio=Math.max(rove,finder)/Math.min(rove,finder);
            assert(Math.abs(numbers[5]-ratio)<0.0051);
            assert(numbers[2].startsWith(ratio<1.005?'Nearly tied':rove<finder?'as fast as Finder':'Finder’s speed advantage'));
          }
        }
      }
    }
    for (const i of [5,1,2,3,4,0]) {
       await click('[data-slide="'+i+'"]');
       await page.$eval('#feature-img',e=>e.decode());
       assert.equal(await page.$eval('#feature-img',e=>
         e.naturalWidth===Number(e.getAttribute('width')) && e.naturalHeight===Number(e.getAttribute('height'))),true);
       if(i===1)assert.match(await sel('#feature-description'),/⌘P to search this Mac/);
       if(i===5) {
         assert.match(await sel('#feature-description'),/Drag one tab onto another.*New Split View with Current Tab/);
         assert.equal(await page.$eval('#feature-img',e=>e.alt.includes('Studio tab group')),true);
       }
       if(i===4) {
         assert.match(await sel('#feature-description'),/open Settings/);
         assert.equal(await page.$eval('#feature-img',e=>e.alt.includes('appearance previews') && e.naturalWidth>700),true);
       }
    }
    if(width===1440||width===393) {
      await click('.play-film');
      await page.waitForFunction(()=>document.querySelector('#story').currentTime>.08,{timeout:10000});
      const [duration,subtitles]=await page.$eval('#story',v=>{v.pause();return [v.duration,v.textTracks[0].cues.length]});
      assert(Math.abs(duration-44)<.1 && subtitles>10);
    }
 }
 for (const [requested,expected] of [['30','30'],['38','38'],['39','39'],['unknown','39']]) {
    await page.goto(url+'?build='+requested+'#speed',{waitUntil:'load',timeout:33000});
    assert.equal(await page.$eval('#edition [aria-pressed=true]', b=>b.dataset.edition),expected);
    assert.equal(await page.$$eval('#bars output', bars=>bars.length),expected==='30'?4:2);
 }
 console.log('Failures',errors);
 assert.equal(errors.length,0);
}
svr.listen(0,'127.0.0.1',async ()=>{
 let browser;
 try {
   browser=await pupe.launch({executablePath:process.env.CHROME_BIN || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,args:['--disable-background-networking','--disable-sync','--no-default-browser-check','--no-first-run','--mute-audio']});
   await pageTests(await browser.newPage());
 } catch (e) {console.error(e);process.exitCode=1}
 finally {await browser?.close();svr.close();}
})
