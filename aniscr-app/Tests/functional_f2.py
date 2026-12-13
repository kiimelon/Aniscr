#!/usr/bin/env python3
"""Measure F2 playlist and persistent resume through the native action endpoint."""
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
    fixtures = [str((args.fixtures / name).resolve(strict=True)) for name in ('episode 01.mkv', 'episode 02.mkv', 'episode 03.mkv')]
    a,b,c = fixtures
    report.update(binary_sha256=sha(binary), platform=platform.platform(),
                  scope='Native action dispatcher, engine observations and disk persistence; not actual menu clicks or physical display.',
                  runtime_mode='benchmark socket; diagnostic GPU settings; not comparable to normal Release performance',
                  fixtures={Path(p).name:sha(Path(p)) for p in fixtures}, sessions=[], planned_checks=25, process_samples=[])
    history_dir = output / 'isolated-history'
    history_dir.mkdir(mode=0o700)
    history_file = history_dir/'playback-history.json'
    env = dict(os.environ, ANISCR_F2_HISTORY_DIR=str(history_dir))
    def disk():
        return json.loads(history_file.read_text()) if history_file.is_file() else None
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
        with tempfile.TemporaryDirectory(prefix='af2-',dir='/tmp') as temp, \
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
    def setup(client):
        # Helpers observe actual engine properties, not only command acknowledgements.
        def names():return [p['filename'] for p in (client.get('playlist') or [])]
        def library():return client.envelope('library')
        def id_for(p):
            wait('native playlist state',library,lambda v:any(x['path']==p for x in v.get('playlist',[])))
            return next(x['id'] for x in library()['playlist'] if x['path']==p)
        def playing():
            return {'path':client.get('path'),'position':client.get('time-pos'),'idle':client.get('idle-active'),'seeking':client.get('seeking')}
        def ready(p):
            return lambda s:s['path']==p and s['idle'] is False and isinstance(s['position'],(int,float)) and s['seeking'] is False
        def seek(t):
            client.call('set_property','pause',True)
            client.call('seek',t,'absolute+exact')
            return wait('exact seek',playing,lambda s:isinstance(s['position'],(int,float)) and abs(s['position']-t)<.15 and s['seeking'] is False)
        def dispatch(action,value='',accepted=True):return lambda:client.dispatch(action,value,accepted)
        return names,library,id_for,playing,ready,seek,dispatch
    with session(1) as (client,child):
        names,library,id_for,playing,ready,seek,dispatch=setup(client)
        row('multi-file-open',dispatch('open-files',json.dumps([a,b])),names,lambda x:x==[a,b])
        wait('first playback',playing,ready(a))
        report['initial_telemetry']=client.snapshot()
        row('append-file',dispatch('playlist-append',json.dumps([c])),names,lambda x:x==[a,b,c])
        row('move-up',dispatch('playlist-up',str(id_for(c))),names,lambda x:x==[a,c,b])
        row('move-down',dispatch('playlist-down',str(id_for(c))),names,lambda x:x==[a,b,c])
        row('remove-file',dispatch('playlist-remove',str(id_for(c))),names,lambda x:x==[a,b])
        row('reject-invalid-id',dispatch('playlist-remove','9223372036854775807',False),names,lambda x:x==[a,b])
        row('next-file',dispatch('playlist-next'),playing,ready(b))
        row('previous-file',dispatch('playlist-prev'),playing,ready(a))
        row('select-entry',dispatch('playlist-play',str(id_for(b))),playing,ready(b))
        row('return-first',dispatch('playlist-play',str(id_for(a))),playing,ready(a))
        row('repeat-off',dispatch('playlist-loop','off'),lambda:[client.get('loop-file'),client.get('loop-playlist')],lambda x:x[0] in ('no',0,False) and x[1] in ('no',0,1,False))
        # Seek near EOF, then let actual playback cross the end naturally.
        seek(float(client.get('duration'))-.6)
        row('natural-eof-next',lambda:client.call('set_property','pause',False),playing,ready(b))
        row('completed-history',lambda:None,disk,lambda x:bool(x and any(r['path']==a and r['completed'] and r['position']==0 for r in x)))
        row('repeat-file-setting',dispatch('playlist-loop','file'),lambda:client.get('loop-file'),lambda x:x=='inf')
        seek(float(client.get('duration'))-.6)
        row('repeat-file-behavior',lambda:client.call('set_property','pause',False),playing,lambda s:ready(b)(s) and s['position']<2)
        row('repeat-list-setting',dispatch('playlist-loop','list'),lambda:[client.get('loop-file'),client.get('loop-playlist')],lambda x:x[0] in ('no',0,False) and x[1]=='inf')
        seek(float(client.get('duration'))-.6)
        row('repeat-list-wrap',lambda:client.call('set_property','pause',False),playing,ready(a))
        row('repeat-disable',dispatch('playlist-loop','off'),lambda:[client.get('loop-file'),client.get('loop-playlist')],lambda x:x[0] in ('no',0,False) and x[1] in ('no',0,1,False))
        row('select-resume-target',dispatch('playlist-play',str(id_for(b))),playing,ready(b))
        measured=seek(5.0)['position']
        report['saved_position_s']=measured
        report['pre_exit_telemetry']=client.snapshot()
        report['process_sample_before_restart']=subprocess.check_output(['ps','-p',str(child.pid),'-o','pid=,%cpu=,rss=,time='],text=True).strip()
    row('history-saved-on-exit',lambda:None,disk,lambda x:bool(x and any(r['path']==b and not r['completed'] and abs(r['position']-measured)<.25 for r in x)))
    (output/'history-before-restart.json').write_text(json.dumps(disk(),indent=2)+'\n')
    with session(2) as (client,child):
        names,library,id_for,playing,ready,seek,dispatch=setup(client)
        row('history-restored',lambda:None,library,lambda v:any(r['path']==b and abs(r['position']-measured)<.25 for r in v.get('history',[])))
        restored=row('resume-after-restart',dispatch('history-open',b),playing,lambda s:ready(b)(s) and abs(s['position']-measured)<.75)
        report['resumed_position_s']=restored['position']
        report['resume_error_s']=abs(restored['position']-measured)
        report['resumed_telemetry']=client.snapshot()
        row('clear-history',dispatch('history-clear'),disk,lambda x:x==[])
    with session(3) as (client,child):
        names,library,id_for,playing,ready,seek,dispatch=setup(client)
        row('cleared-history-persists',dispatch('history-open',b,False),disk,lambda x:x==[])
        row('reject-unknown-path',dispatch('open-files',json.dumps([str(output/'missing.mkv')]),False),names,lambda x:x==[])
    report['status']='pass' if all(x['status']=='pass' for x in report['checks']) and len(report['sessions'])==3 and len(report['checks'])==report['planned_checks'] else 'fail'


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--app',type=Path,required=True)
    p.add_argument('--fixtures',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True)
    a=p.parse_args();a.output=a.output.resolve();a.output.mkdir(parents=True,exist_ok=False)
    report={'status':'fail','checks':[]}
    try:run(a,report)
    except Exception as exc:report['error']=str(exc)
    finally:
        (a.output/'summary.json').write_text(json.dumps(report,indent=2)+'\n')
        print('RESULT:',report['status'],a.output/'summary.json',flush=True)
    return 0 if report['status']=='pass' else 1

if __name__=='__main__':raise SystemExit(main())
