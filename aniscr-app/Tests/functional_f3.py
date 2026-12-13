#!/usr/bin/env python3
"""Measure F3 settings, media information and recovery through the native action endpoint."""
import argparse
import contextlib
import hashlib
import json
import os
import platform
import socket
import subprocess
import tempfile
import time
import uuid
from pathlib import Path


def sha(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest() if hasattr(hashlib, 'file_digest') else hashlib.sha256(f.read()).hexdigest()


def wait(label, fn, check, timeout=15):
    until = time.monotonic() + timeout
    last = None
    while time.monotonic() < until:
        last = fn()
        if check(last):
            return last
        time.sleep(.05)
    raise RuntimeError(f'{label}: timeout; last={last!r}')


class Client:
    def __init__(self, endpoint, log):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(8)
        self.sock.connect(str(endpoint))
        self.reader = self.sock.makefile('rb')
        self.log = log
        self.seq = 0

    def record(self, direction, data):
        self.log.write(json.dumps({'monotonic_ns': time.monotonic_ns(), 'direction': direction, 'data': data}) + '\n')
        self.log.flush()

    def call(self, *args, optional=False):
        self.seq += 1
        request = {'command': list(args), 'request_id': self.seq}
        self.record('request', request)
        self.sock.sendall((json.dumps(request) + '\n').encode())
        while True:
            line = self.reader.readline()
            if not line:
                raise RuntimeError('IPC disconnected')
            reply = json.loads(line)
            self.record('reply', reply)
            if reply.get('request_id') != self.seq:
                continue
            if reply.get('error') == 'success':
                return reply.get('data')
            if optional and reply.get('error') in ('property unavailable', 'property not found'):
                return None
            raise RuntimeError(f'{args!r}: {reply!r}')

    def get(self, prop):
        return self.call('get_property', prop, optional=True)

    def envelope(self, name):
        raw = self.get('user-data/aniscr/' + name)
        return json.loads(raw) if isinstance(raw, str) else (raw or {})

    def dispatch(self, action, value='', accepted=True):
        req = uuid.uuid4().hex
        self.call('script-message', 'aniscr-functional', req, action, str(value))
        ack = wait('native dispatch', lambda: self.envelope('functional'), lambda v: v.get('request_id') == req)
        if ack.get('dispatched') is not accepted:
            raise RuntimeError(f'Unexpected dispatch result: {ack}')
        return ack

    def snapshot(self):
        req = uuid.uuid4().hex
        self.call('script-message', 'aniscr-snapshot', req)
        return wait('telemetry', lambda: self.envelope('telemetry'), lambda v: v.get('request_id') == req)['snapshot']

    def close(self):
        self.reader.close()
        self.sock.close()


def run(args, report):
    output = args.output
    binary = args.app.resolve(strict=True) / 'Contents/MacOS/Aniscr'
    fixtures = [str((args.fixtures / name).resolve(strict=True)) for name in ('language tracks.mkv', 'corrupt media.mkv')]
    a,b = fixtures
    report.update(binary_sha256=sha(binary), platform=platform.platform(),
                  scope='Native settings dispatcher, engine observations and isolated disk persistence; not actual menu clicks, subtitle appearance or physical display.',
                  runtime_mode='benchmark socket; diagnostic GPU settings; not comparable to normal Release performance',
                  fixtures={Path(p).name:sha(Path(p)) for p in fixtures}, sessions=[], planned_checks=25+(2 if args.nas_file else 0), process_samples=[])
    history_dir = output / 'isolated-history'
    history_dir.mkdir(mode=0o700)
    history_file = history_dir/'playback-history.json'
    env = dict(os.environ, ANISCR_F2_HISTORY_DIR=str(history_dir))
    settings_dir=output/'isolated-settings';settings_dir.mkdir(mode=0o700)
    settings_file=settings_dir/'preferences-v1.json'
    env['ANISCR_F3_SETTINGS_DIR']=str(settings_dir)
    def disk():
        try:return json.loads(settings_file.read_text())
        except (OSError,ValueError):return None
    running_pid = None
    def row(name, action, observe, predicate, timeout=15):
        item={'name':name,'status':'fail'}; report['checks'].append(item)
        start=time.monotonic_ns()
        try:
            item['before']=observe()
            item['dispatch']=action()
            item['after']=wait(name,observe,predicate,timeout)
            item['status']='pass'
            return item['after']
        except Exception as exc:
            item['error']=str(exc)
            raise
        finally:
            item['elapsed_ms']=(time.monotonic_ns()-start)/1e6
            if running_pid is not None:
                sample=subprocess.run(['ps','-p',str(running_pid),'-o','pid=,%cpu=,rss=,time='],capture_output=True,text=True)
                report['process_samples'].append({'check':name,'monotonic_ns':time.monotonic_ns(),'raw_ps':sample.stdout.strip(),'returncode':sample.returncode})
            print(json.dumps(item),flush=True)
    @contextlib.contextmanager
    def session(number):
        nonlocal running_pid
        evidence={'session':number,'exit_code':None,'socket_removed':False}; report['sessions'].append(evidence)
        with tempfile.TemporaryDirectory(prefix='af3-',dir='/tmp') as temp, \
             (output/f'application-{number}.log').open('w') as app_log, \
             (output/f'ipc-{number}.jsonl').open('w') as ipc_log:
            endpoint=Path(temp)/'mpv'
            child=subprocess.Popen([str(binary),'--benchmark-socket',str(endpoint)],env=env,stdout=app_log,stderr=subprocess.STDOUT)
            running_pid=child.pid
            client=None
            try:
                wait('socket startup',lambda:endpoint.exists(),bool,25)
                client=Client(endpoint,ipc_log)
                evidence['presentation']=wait('attached window',lambda:client.envelope('presentation'),lambda x:x.get('window_attached') is True)
                yield client,child
                try: client.call('quit')
                except RuntimeError as exc:
                    if str(exc)!='IPC disconnected': raise
                evidence['exit_code']=child.wait(timeout=20)
                evidence['socket_removed']=not endpoint.exists()
                if evidence['exit_code']!=0 or not evidence['socket_removed']: raise RuntimeError(f'Unclean shutdown: {evidence}')
            finally:
                if client: client.close()
                if child.poll() is None:
                    child.terminate()
                    try:child.wait(timeout=5)
                    except subprocess.TimeoutExpired:child.kill(); child.wait()
                evidence['actual_exit_code']=child.returncode
                running_pid=None
    def prefs(client):return client.envelope('preferences')
    def options(client):
        values={k:client.get('options/'+k) for k in ('hwdec','alang','slang','sub-font','sub-font-size','sub-bold','screenshot-format')}
        for key in ('hwdec','alang','slang'):
            if isinstance(values[key],list) and len(values[key])==1:values[key]=values[key][0]
        return values
    def playing(client):
        return {'path':client.get('path'),'position':client.get('time-pos'),'idle':client.get('idle-active'), 'seeking':client.get('seeking'),'hwdec':client.get('hwdec-current'),'codec':client.get('video-codec')}
    def ready(v,path):return v['path']==path and v['idle'] is False and v['seeking'] is False and isinstance(v['position'],(int,float)) and bool(v['codec'])
    def selected(client):
        return {t['type']:t.get('lang') for t in (client.get('track-list') or []) if t.get('selected') and t.get('type') in ('audio','sub')}
    def apply(client,value):return client.dispatch('settings-apply',json.dumps(value))
    def same_prefs(client,value):return {'runtime':prefs(client),'disk':disk()}
    def match(v,value):return v['runtime'].get('preferences')==value and v['runtime'].get('result') in ('ready','applied') and v['disk']==value
    def image(path,kind):
        if not path.is_file():return None
        data=path.read_bytes()
        if kind=='jpg':valid=data.startswith(b'\xff\xd8\xff') and data.endswith(b'\xff\xd9')
        else:valid=data.startswith(b'\x89PNG\r\n\x1a\n') and data[-8:-4]==b'IEND'
        return {'valid':valid,'bytes':len(data),'sha256':sha(path),'path':str(path)}
    defaults={'hardwareDecode':'auto','audioLanguage':'auto','subtitleLanguage':'auto','subtitleFont':'sans-serif','subtitleSize':38,'subtitleBold':False,'screenshotFormat':'png','screenshotDirectory':''}
    screenshots=output/'screenshots';screenshots.mkdir()
    chosen=dict(defaults,hardwareDecode='no',audioLanguage='fra',subtitleLanguage='fra',subtitleFont='Helvetica',subtitleSize=46,subtitleBold=True,screenshotFormat='jpg',screenshotDirectory=str(screenshots))
    invalid=dict(chosen,subtitleSize=999)
    with session(1) as (client,child):
        row('initial-defaults',lambda:None,lambda:prefs(client),lambda v:v.get('preferences')==defaults and v.get('storage_available') is True)
        row('apply-and-save',lambda:apply(client,chosen),lambda:same_prefs(client,chosen),lambda v:match(v,chosen))
        row('engine-options',lambda:None,lambda:options(client),lambda v:v['hwdec'] in ('no',False) and v['alang'] in ('fra',['fra']) and v['slang'] in ('fra',['fra']) and v['sub-font']=='Helvetica' and float(v['sub-font-size'])==46 and v['sub-bold'] in (True,'yes') and v['screenshot-format'] in ('jpg','jpeg'))
        row('reject-invalid-settings',lambda:client.dispatch('settings-apply',json.dumps(invalid),False),lambda:same_prefs(client,chosen),lambda v:match(v,chosen))
        row('open-multilingual-media',lambda:client.dispatch('open-files',json.dumps([a])),lambda:playing(client),lambda v:ready(v,a))
        row('software-decoder-active',lambda:None,lambda:playing(client),lambda v:ready(v,a) and v['hwdec'] in ('no',False))
        row('preferred-audio-and-subtitle',lambda:None,lambda:selected(client),lambda v:v.get('audio')=='fra' and v.get('sub')=='fra')
        client.call('set_property','pause',True)
        client.call('seek',3,'absolute+exact')
        wait('seek',lambda:playing(client),lambda v:ready(v,a) and abs(v['position']-3)<.2)
        row('media-information',lambda:client.dispatch('media-info'),lambda:client.envelope('media-info'),lambda v:v.get('sequence',0)>0 and v.get('media',{}).get('path')==a and bool(v['media'].get('video-codec')) and len(v['media'].get('track-list') or [])==5)
        jpg=screenshots/'preferred format.jpg'
        row('jpeg-screenshot',lambda:client.dispatch('screenshot',str(jpg)),lambda:image(jpg,'jpg'),lambda v:bool(v and v['valid']))
        report['software_telemetry']=client.snapshot()
    with session(2) as (client,child):
        row('preferences-restored',lambda:None,lambda:same_prefs(client,chosen),lambda v:match(v,chosen))
        row('engine-options-restored',lambda:None,lambda:options(client),lambda v:v['hwdec'] in ('no',False) and v['alang'] in ('fra',['fra']) and v['slang'] in ('fra',['fra']) and float(v['sub-font-size'])==46 and v['sub-bold'] in (True,'yes') and v['screenshot-format'] in ('jpg','jpeg'))
        explicit=dict(chosen,hardwareDecode='videotoolbox')
        row('explicit-videotoolbox-setting',lambda:apply(client,explicit),lambda:{'settings':same_prefs(client,explicit),'options':options(client)},lambda v:match(v['settings'],explicit) and v['options']['hwdec']=='videotoolbox')
        row('explicit-videotoolbox-playback',lambda:client.dispatch('open-files',json.dumps([a])),lambda:playing(client),lambda v:ready(v,a) and v['hwdec']=='videotoolbox')
        client.call('stop')
        wait('idle before reset',lambda:client.get('idle-active'),lambda v:v is True)
        row('reset-defaults',lambda:client.dispatch('settings-reset'),lambda:same_prefs(client,defaults),lambda v:match(v,defaults))
        row('hardware-auto-setting',lambda:None,lambda:options(client),lambda v:v['hwdec']=='auto' and v['screenshot-format']=='png' and float(v['sub-font-size'])==38 and v['sub-bold'] in (False,'no'))
        idle_queue=client.get('playlist')
        row('reject-missing-file',lambda:client.dispatch('open-files',json.dumps([str(output/'missing.mkv')]),False),lambda:client.get('playlist'),lambda v:v==idle_queue)
        row('reject-directory',lambda:client.dispatch('open-files',json.dumps([str(output)]),False),lambda:client.get('playlist'),lambda v:v==idle_queue)
        row('corrupt-file-engine-error',lambda:client.dispatch('open-files',json.dumps([b])),lambda:client.envelope('playback-error'),lambda v:v.get('sequence',0)>0 and v.get('code',0)<0)
        wait('idle after bad media',lambda:client.get('idle-active'),lambda v:v is True)
        row('recover-valid-media',lambda:client.dispatch('open-files',json.dumps([a])),lambda:playing(client),lambda v:ready(v,a))
        row('hardware-decode-active',lambda:None,lambda:playing(client),lambda v:ready(v,a) and v['hwdec']=='videotoolbox')
        png=screenshots/'default format.png'
        row('png-screenshot',lambda:client.dispatch('screenshot',str(png)),lambda:image(png,'png'),lambda v:bool(v and v['valid']))
        report['hardware_telemetry']=client.snapshot()
    with session(3) as (client,child):
        row('reset-persists-after-restart',lambda:None,lambda:same_prefs(client,defaults),lambda v:match(v,defaults))
        row('reset-engine-options-after-restart',lambda:None,lambda:options(client),lambda v:v['hwdec']=='auto' and float(v['sub-font-size'])==38 and v['screenshot-format']=='png')
        if args.nas_file:
            path=Path(args.nas_file).resolve(strict=True)
            mounts=subprocess.check_output(['/sbin/mount'],text=True).splitlines()
            matching=[]
            for line in mounts:
                if ' on ' not in line or ' (' not in line:continue
                mount,flags=line.rsplit(' (',1);mount=mount.split(' on ',1)[1];fs=flags.split(',',1)[0].rstrip(')')
                if fs in ('smbfs','nfs','afpfs','webdav') and (str(path)==mount or str(path).startswith(mount.rstrip('/')+'/')):matching.append((mount,fs))
            if not matching:raise RuntimeError('NAS file is not on a verified mounted network filesystem')
            report['nas_mount']={'mount':max(matching,key=lambda x:len(x[0]))[0],'filesystem':max(matching,key=lambda x:len(x[0]))[1],'path':str(path),'size':path.stat().st_size}
            start=row('nas-mounted-media-open',lambda:client.dispatch('open-files',json.dumps([str(path)])),lambda:playing(client),lambda v:ready(v,str(path)))
            row('nas-playback-progress',lambda:None,lambda:playing(client),lambda v:ready(v,str(path)) and v['position']>start['position']+.5)
            report['nas_telemetry']=client.snapshot()
    # Deliberately damaged settings must not prevent playback or silently overwrite the evidence.
    bad=b'{invalid preferences\n';settings_file.write_bytes(bad)
    with session(4) as (client,child):
        row('corrupt-settings-fallback',lambda:None,lambda:{'runtime':prefs(client),'unchanged':settings_file.read_bytes()==bad},lambda v:v['runtime'].get('preferences')==defaults and v['unchanged'])
        row('repair-corrupt-settings',lambda:client.dispatch('settings-reset'),lambda:same_prefs(client,defaults),lambda v:match(v,defaults))
    report['status']='pass' if all(x['status']=='pass' for x in report['checks']) and len(report['sessions'])==4 and len(report['checks'])==report['planned_checks'] else 'fail'


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--app',type=Path,required=True)
    p.add_argument('--fixtures',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True)
    p.add_argument('--nas-file')
    a=p.parse_args();a.output=a.output.resolve();a.output.mkdir(parents=True,exist_ok=False)
    report={'status':'fail','checks':[]}
    try:run(a,report)
    except Exception as exc:report['error']=str(exc)
    finally:
        (a.output/'summary.json').write_text(json.dumps(report,indent=2)+'\n')
        print('RESULT:',report['status'],a.output/'summary.json',flush=True)
    return 0 if report['status']=='pass' else 1

if __name__=='__main__':raise SystemExit(main())
