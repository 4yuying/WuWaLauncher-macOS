"""Read-only smoke test. Only launch our own menu app, when the game is absent."""
import hashlib
import subprocess as sp
import time
import sys
import os
from pathlib import Path

def output(*cmd):
    return sp.check_output(cmd).decode('utf-8').strip()

def before():
    power = hashlib.sha256(sp.check_output(['/usr/bin/pmset','-g','custom'])).hexdigest()
    startup = sorted(x.name for x in Path.home().joinpath('Library/LaunchAgents').glob('*wuwa*'))
    return (power, startup)

binary = str(Path(sys.argv[1]).resolve() / 'Contents/MacOS/WuWaPlayMode')
state = output(binary,'--check')
print(state)
assert 'gameRunning=false' in state
assert 'oldLauncher=false' in state
assert 'audioCheck=true' in state
assert 'gameInstalled=true' in state
assert sp.run([binary,'--private-lease'],stdin=sp.DEVNULL).returncode == 20
initial = before()
p = sp.Popen([binary],stdin=sp.DEVNULL)
try:
    time.sleep(1.0)
    assert p.poll() is None
    assert os.path.realpath(output('/bin/ps','-p',str(p.pid),'-o','comm=')) == binary
    entry = output('/bin/ps','-p',str(p.pid),'-o','time=')
    time.sleep(5.4)
    assert p.poll() is None
    assert sp.run(['/usr/bin/pgrep','-P',str(p.pid)],stdout=sp.DEVNULL).returncode == 1
    print('Idle CPU time', entry, '->',output('/bin/ps','-p',str(p.pid),'-o','time='),
          'RSS KiB', output('/bin/ps','-p',str(p.pid),'-o','rss='))
finally:
    if p.poll() is None:
        p.terminate()
    assert p.wait(timeout=6)==0
assert initial==before()
assert 'gameRunning=false' in output(binary,'--check')
print('Idle launch and clean quit verified. No child, no power or startup changes.')
