#!/usr/bin/env python3
"""Check shipped CSS's legacy toast callback contract and reduced-motion spinner.

Host-side: python3 scripts/test-motion-browser.py [fixture URL]
Requires installed Chrome and Python websocket-client. URL must load filemanager.css.
This compatibility fixture test does not replace authenticated workflow checks.
"""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import urllib.request

import websocket

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('url', nargs='?', default=(Path(__file__).parent/'fixtures/toast-compatibility.html').resolve().as_uri())
args = parser.parse_args()
profile = tempfile.mkdtemp(prefix='uberpanel-motion-chrome-')
chrome = subprocess.Popen([
    shutil.which('google-chrome') or 'chromium', '--headless=new', '--no-sandbox',
    '--disable-background-networking', '--disable-component-update', '--disable-sync',
    '--no-first-run', '--remote-debugging-port=0', '--remote-allow-origins=http://localhost',
    '--user-data-dir=' + profile, 'about:blank'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try:
    for _ in range(100):
        active = Path(profile) / 'DevToolsActivePort'
        if active.exists():
            break
        time.sleep(.1)
    port = active.read_text().splitlines()[0]
    target = json.load(urllib.request.urlopen('http://127.0.0.1:' + port + '/json'))[0]
    ws = websocket.create_connection(target['webSocketDebuggerUrl'], origin='http://localhost', timeout=20)
    sequence = 0

    def call(method, params=None):
        global sequence
        sequence += 1
        ws.send(json.dumps({'id': sequence, 'method': method, 'params': params or {}}))
        while True:
            reply = json.loads(ws.recv())
            if reply.get('id') == sequence:
                assert 'error' not in reply, reply
                return reply.get('result', {})

    def evaluate(expression, promise=False):
        result = call('Runtime.evaluate', {'expression': expression, 'returnByValue': True, 'awaitPromise': promise})
        assert 'exceptionDetails' not in result, result
        return result['result'].get('value')

    call('Page.enable')
    call('Page.navigate', {'url': args.url})
    for _ in range(100):
        if evaluate('document.readyState') == 'complete':
            break
        time.sleep(.1)
    count = 0
    for preference in ('no-preference', 'reduce'):
        call('Emulation.setEmulatedMedia', {'features': [{'name': 'prefers-reduced-motion', 'value': preference}]})
        for position in ('top-left', 'bottom-left', 'top-right', 'bottom-right', 'top-center', 'bottom-center'):
            for kind in ('enter', 'leave'):
                result = evaluate('''(async () => {
const element=document.createElement('div');
element.textContent='File operation completed';
element.className='Vue-Toastification__toast '+''' + json.dumps(position) + ''';
document.body.append(element);
const completed=new Promise((resolve,reject)=>{
 element.addEventListener('animationend',e=>resolve(e.animationName),{once:true});
 setTimeout(()=>reject(new Error('animationend callback missing')),1000);
});
element.classList.add('Vue-Toastification__bounce-''' + kind + '''-active');
const style=getComputedStyle(element);
const result={duration:parseFloat(style.animationDuration),transform:style.transform};
result.callback=await completed;
result.opacity=getComputedStyle(element).opacity;
element.remove();return result;
})()''', True)
                assert result['callback'] == ('toastAppear' if kind == 'enter' else 'toastDismiss'), result
                assert result['transform'] in ('none', 'matrix(1, 0, 0, 1, 0, 0)'), result
                assert result['opacity'] == ('1' if kind == 'enter' else '0'), result
                assert result['duration'] == (.001 if preference == 'reduce' else .15), result
                count += 1
        result = evaluate('''(() => {
const main=document.createElement('main');
main.innerHTML='<div class="spinner"><div></div></div>';
document.body.append(main);
const style=getComputedStyle(main.querySelector('.spinner > div'));
const result={name:style.animationName,opacity:style.opacity,transform:style.transform};
main.remove();return result;
})()''')
        assert result['name'] == ('none' if preference == 'reduce' else 'loadingPulse'), result
        if preference == 'reduce':
            assert result['opacity'] == '1' and result['transform'] == 'none', result
        count += 1
    print(f'PASS {count} browser cases: all toast positions, enter/exit animationend, stationary fades and reduced-motion spinner')
finally:
    chrome.terminate()
    chrome.wait(timeout=10)
    shutil.rmtree(profile)
