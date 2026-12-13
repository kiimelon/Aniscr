#!/usr/bin/env python3
"""Measure Functional Edition F1 through the private native-app action endpoint."""
import argparse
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


def make_fixture(ffmpeg, output):
    embedded = output / 'embedded.srt'
    external = output / 'external subtitle.srt'
    embedded.write_text('1\n00:00:00,000 --> 00:00:30,000\nEmbedded subtitle\n')
    external.write_text('1\n00:00:00,000 --> 00:00:30,000\nExternal subtitle\n')
    media = output / 'two audio tracks.mkv'
    args = [str(ffmpeg), '-nostdin', '-y', '-f', 'lavfi', '-i', 'testsrc2=size=640x360:rate=25',
            '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000',
            '-f', 'lavfi', '-i', 'sine=frequency=880:sample_rate=48000', '-i', str(embedded),
            '-map', '0:v', '-map', '1:a', '-map', '2:a', '-map', '3:s', '-t', '45',
            '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-c:s', 'srt',
            '-metadata:s:a:0', 'language=eng', '-metadata:s:a:1', 'language=fra', str(media)]
    with (output / 'fixture-build.log').open('w') as log:
        subprocess.run(args, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=180)
    return media, external


def run(args, report):
    output = args.output
    app = args.app.resolve(strict=True) / 'Contents/MacOS/Aniscr'
    report['binary_sha256'] = sha(app)
    report['platform'] = platform.platform()
    report['environment'] = {name: subprocess.run(cmd, capture_output=True, text=True).stdout.strip()
                             for name, cmd in [('hardware', ['sysctl', '-n', 'machdep.cpu.brand_string']),
                                               ('console_user', ['stat', '-f', '%Su', '/dev/console']),
                                               ('os', ['sw_vers'])]}
    report['scope'] = 'Native action dispatcher and engine observations; no physical display or actual menu-click certification.'
    report['runtime_mode'] = 'benchmark socket; diagnostic GPU settings; not comparable to normal Release performance'
    media, external = make_fixture(args.ffmpeg.resolve(strict=True), output)
    report['fixture_sha256'] = sha(media)
    with tempfile.TemporaryDirectory(prefix='af1-', dir='/tmp') as temp, \
            (output / 'application.log').open('w') as app_log, (output / 'ipc.jsonl').open('w') as ipc_log:
        endpoint = Path(temp) / 'mpv'
        child = subprocess.Popen([str(app), '--benchmark-socket', str(endpoint)], stdout=app_log, stderr=subprocess.STDOUT)
        client = None
        try:
            wait('socket startup', lambda: endpoint.exists(), bool, 25)
            client = Client(endpoint, ipc_log)
            get = client.get
            report['presentation'] = wait('attached window', lambda: client.envelope('presentation'), lambda v: v.get('window_attached') is True)
            client.call('loadfile', str(media), 'replace')
            wait('playback', lambda: get('time-pos'), lambda x: isinstance(x, (int, float)) and x > .5)
            report['initial_telemetry'] = client.snapshot()
            report['initial_tracks'] = get('track-list')
            if report['initial_telemetry'].get('audio_output') != 'coreaudio':
                raise RuntimeError('CoreAudio output was not established; environment needs review')
            client.call('set_property', 'pause', True)
            wait('pause', lambda: get('pause'), lambda v: v is True)
            client.call('seek', 10, 'absolute+exact')
            wait('initial seek', lambda: get('time-pos'), lambda v: isinstance(v, (int, float)) and abs(v-10)<.12)
            wait('initial seek completion', lambda: get('seeking'), lambda v: v is False)
            def case(name, action, value, observe, predicate, expected_dispatch=True):
                start = time.monotonic_ns()
                row = {'name': name, 'action': action, 'value': value, 'status': 'fail'}
                try:
                    row['before'] = observe()
                    row['dispatch'] = client.dispatch(action, value, expected_dispatch)
                    row['after'] = wait(name, observe, predicate)
                    row['status'] = 'pass'
                except Exception as exc:
                    row['error'] = str(exc)
                finally:
                    row['elapsed_ms'] = (time.monotonic_ns() - start) / 1e6
                    report['checks'].append(row)
                    print(json.dumps(row), flush=True)
            tracks = lambda: get('track-list') or []
            ids = [r['id'] for r in tracks() if r['type'] == 'audio']
            subs = [r['id'] for r in tracks() if r['type'] == 'sub']
            if len(ids) != 2 or len(subs) != 1:
                raise RuntimeError(f'Unexpected fixture tracks: {tracks()}')
            selected = lambda t: [r['id'] for r in tracks() if r['type'] == t and r.get('selected')]
            for i in reversed(ids):
                case('audio-track-' + str(i), 'select-audio', str(i), lambda: selected('audio'), lambda x: x == [i])
            case('subtitle-off', 'select-subtitle', 'no', lambda: selected('sub'), lambda x: x == [])
            case('embedded-subtitle', 'select-subtitle', str(subs[0]), lambda: selected('sub'), lambda x: x == subs)
            case('external-subtitle', 'subtitle-file', str(external), tracks,
                 lambda x: any(r['type'] == 'sub' and r.get('external') and r.get('selected') for r in x))
            for value in (0.5, 1.5, 2, 1):
                case(f'speed-{value}', 'speed', str(value), lambda: get('speed'), lambda x: isinstance(x,(int,float)) and abs(x-value)<.001)
            for action, prop in [('audio-delay', 'audio-delay'), ('subtitle-delay', 'sub-delay')]:
                case(action+'-reset', 'reset-'+action, '', lambda: get(prop), lambda x: isinstance(x,(int,float)) and abs(x)<.001)
                case(action+'-plus', action, '0.1', lambda: get(prop), lambda x: isinstance(x,(int,float)) and abs(x-.1)<.002)
                case(action+'-minus', action, '-0.1', lambda: get(prop), lambda x: isinstance(x,(int,float)) and abs(x)<.002)
            for delta in (5,-5):
                target = get('time-pos') + delta
                case(f'seek-{delta}', 'seek-relative', str(delta), lambda: get('time-pos'), lambda x: isinstance(x,(int,float)) and abs(x-target)<.15)
                wait('seek completion', lambda: get('seeking'), lambda v: v is False)
            image = output / 'frame.png'
            def png():
                if not image.is_file(): return None
                data = image.read_bytes()
                if len(data)<33 or data[:8] != b'\x89PNG\r\n\x1a\n' or data[-8:] != b'IEND\xaeB`\x82': return None
                return {'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest(),'width':int.from_bytes(data[16:20],'big'),'height':int.from_bytes(data[20:24],'big')}
            case('screenshot', 'screenshot', str(image), png, lambda x: bool(x and x['width']>0 and x['height']>0))
            case('reject-invalid-speed', 'speed', '99', lambda: get('speed'), lambda x: x==1, False)
            report['final_tracks'] = tracks()
            report['final_telemetry'] = client.snapshot()
            report['process_sample'] = subprocess.check_output(['ps','-p',str(child.pid),'-o','pid=,%cpu=,rss=,time='], text=True).strip()
            client.call('set_property', 'pause', False)
            client.call('stop')
            wait('stop', lambda: get('idle-active'), lambda v: v is True)
            try:
                client.call('quit')
            except RuntimeError as exc:
                if str(exc) != 'IPC disconnected': raise
            report['exit_code'] = child.wait(timeout=15)
            report['socket_removed'] = not endpoint.exists()
            report['status'] = 'pass' if all(c['status']=='pass' for c in report['checks']) and report['exit_code']==0 and report['socket_removed'] else 'fail'
        finally:
            if client: client.close()
            if child.poll() is None:
                child.terminate()
                try: child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    child.kill(); child.wait()


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--app', type=Path, required=True)
    p.add_argument('--ffmpeg', type=Path, required=True)
    p.add_argument('--output', type=Path, required=True)
    a = p.parse_args(); a.output = a.output.resolve(); a.output.mkdir(parents=True, exist_ok=False)
    report = {'status':'fail','checks':[]}
    try: run(a, report)
    except Exception as exc:
        report['error'] = str(exc)
    finally:
        (a.output/'summary.json').write_text(json.dumps(report,indent=2)+'\n')
        print('RESULT:',report['status'],a.output/'summary.json', flush=True)
    return 0 if report['status']=='pass' else 1

if __name__ == '__main__':
    raise SystemExit(main())
