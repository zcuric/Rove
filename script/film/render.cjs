// Feed an offline canvas to ffmpeg at a fixed frame rate. The app captures
// retain their own timestamps. No remote fonts, templates or network assets.
'use strict';
const fs = require('node:fs');
const http = require('node:http');
const {join, resolve} = require('node:path');
const assert = require('node:assert/strict');
const {once} = require('node:events');
const {spawn} = require('node:child_process');
const puppeteer = require(process.env.ROVE_CHROME_LIB
    ? join(process.env.ROVE_CHROME_LIB, 'puppeteer-core') : 'puppeteer-core');
const app = resolve(__dirname, '../..');
const [folder, mode, destination] = process.argv.slice(2);
const work = resolve(folder);
const graphic = ['share', 'poster'].includes(mode);
const movie = ['movie', 'opening', 'lookup', 'tour'].includes(mode);
assert(graphic || mode === 'proof' || movie);
const output = resolve(destination);
assert(!fs.existsSync(output), 'Choose a new destination');
const reference = JSON.parse(fs.readFileSync(join(work,'facts.json')));
assert.equal(reference.count, 50000);
for (const name of ['finder','rove']) {
    const data = reference[name], sorted = [...data.opens].sort((a,b) => a-b);
    assert.equal(sorted.length,20);
    assert(Math.abs((sorted[9]+sorted[10])/2-data.median) < 0.001);
}

const root = '<!doctype html><meta charset="utf-8"><link rel="stylesheet" href="/font.css"><canvas id="screen"></canvas><script type="module" src="/art.js"></script>';
const server = http.createServer((request, response) => {
    const url = request.url;
    if (url === '/') { response.setHeader('content-type','text/html'); return response.end(root); }
    let file;
    if (url === '/art.js') file = join(__dirname, 'art.js');
    if (/^\/(font\.css|art\/[a-z0-9-]+\.(png|jpg))$/.test(url)) file = join(app, 'site', url);
    if (/^\/((open\/(first|repeat)|lookup)\/(finder|rove)|workflow)\/(manifest\.json|[0-9]+\.(png|jpg))$/.test(url)) {
        file = join(work,url);
    }
    if (!file || !fs.existsSync(file)) { response.writeHead(404); response.end(); return; }
    response.setHeader('content-type', {
        js: 'application/javascript', css: 'text/css', json: 'application/json',
        jpg: 'image/jpeg', png: 'image/png'
    }[file.split('.').pop()]);
    fs.createReadStream(file).pipe(response);
});

const fps = mode === 'opening' || mode === 'lookup' ? 60 : 30;
const film = mode === 'movie';
async function render() {
    server.listen(0, '127.0.0.1');
    await once(server,'listening');
    const browser = await puppeteer.launch({
        executablePath: process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
        headless: true, args:['--disable-background-networking','--disable-sync','--no-default-browser-check','--no-first-run','--mute-audio']
    });
    let pipe;
    try {
        const page = await browser.newPage();
        const errors = [];
        page.on('pageerror', e => errors.push(e));
        await page.goto('http://127.0.0.1:'+server.address().port+'/');
        if(errors.length) throw errors[0];
        const duration = await page.evaluate((...args) => window.start(...args), mode, reference);
        const frame = async (scene, time, jpeg=false) => {
            const data = await page.evaluate(async (...args) => window.paint(...args), scene, time, jpeg);
            if (errors.length) throw errors[0];
            return Buffer.from(data, 'base64');
        };
        if (mode === 'proof') {
            fs.mkdirSync(output);
            const list = JSON.parse(process.env.PROOF || '{"movie":[1.9,3.8,5.6,7.3,9.73,11.87,14.9,17.4,19.5,21.7,23.26,25.4,27.7,30.5,32.84,36.99,40.5,43.32],"share":[0],"poster":[0]}');
            for (const [scene, times] of Object.entries(list)) {
                for (const time of times) {
                    const image = await frame(scene, time, true);
                    fs.writeFileSync(join(output, scene+'-'+String(time.toFixed(2)).padStart(5,'0')+'.jpg'),image);
                }
            }
        } else if (graphic) {
            fs.writeFileSync(output, await frame(mode,0,true));
        } else {
            const frames = Math.round(fps*duration);
            const args = ['-loglevel','error','-n','-f','image2pipe','-framerate',String(fps),'-vcodec','png','-i','pipe:0'];
            if (film) args.push('-i',join(work,'mix.wav'),'-map','0:v','-map','1:a','-c:a','aac','-b:a','192k');
            args.push('-vf','scale=out_color_matrix=bt709:out_range=tv,format=yuv420p',
                '-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709',
                '-c:v','libx264','-preset','medium','-profile:v','high','-crf',film?'17':'16',
                '-threads','4','-g',String(fps*2),'-movflags','+faststart',output);
            pipe = spawn('ffmpeg',args,{stdio:['pipe','ignore','inherit']});
            const done=once(pipe,'exit');
            pipe.stdin.on('error', e => errors.push(e));
            for (let i=0; i<frames; ++i) {
                if (i%(fps*4)===0) console.log(mode, i/fps, 'of', duration);
                const image = await frame(mode,i/fps);
                if (!pipe.stdin.write(image)) await once(pipe.stdin,'drain');
            }
            pipe.stdin.end();
            const [status] = await done;
            assert.equal(status,0);
            console.log('Encoded', frames, 'frames');
        }
    } finally {
        if (pipe && pipe.exitCode === null) pipe.stdin.end();
        await browser.close();
    }
}
render().catch(e => { console.error(e); process.exitCode = 1; }).finally(()=>server.close());
