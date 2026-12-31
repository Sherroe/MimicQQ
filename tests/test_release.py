"""Exercise the extracted launchers without opening QQ, a browser or a chat."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile


IMPORTS = """
import sys, pathlib, bridge, chat, window_guard, websockets
from websockets.sync.server import serve
root = pathlib.Path(bridge.__file__).parent
assert sys.flags.isolated and sys.maxsize > 2**32
assert all(pathlib.Path(p).resolve().is_relative_to(root) for p in sys.path)
assert websockets.__version__ == '17.4'
"""

# Override the dispatcher only in the test copy. Keep the real PowerShell
# initialization, JSON line protocol, helper compilation and process plumbing.
DISPATCH = """
function ProcessRequest($req){
 if($req.op -ne 'window'){throw 'Unexpected operation'}
 Add-Type -Path (Resolve-Path 'AttachmentPaste.cs') -ReferencedAssemblies System.Drawing,System.Windows.Forms
 Add-Type -Path (Resolve-Path 'PictureThumbnail.cs') -ReferencedAssemblies System.Drawing
 return @{simulated=$true}
}
"""

GUARD = """
import sys, json
from pathlib import Path
if sys.argv[1:] == ['--restore']:
    assert Path(sys.executable).name.lower() == 'pythonw.exe'
    Path('restore.ok').touch()
else:
    assert Path(sys.executable).name.lower() == 'python.exe'
    assert json.loads(sys.stdin.readline()) == {'simulated': True}
    sys.stdin.read()
    Path('guard.ok').touch()
"""

CHAT = """
import http.client, os, sys, pathlib
import packed_chat as app
assert os.environ['MIMICQQ_PORTABLE'] == '1'
assert pathlib.Path(sys.executable).name.lower() == 'pythonw.exe'
app.find_browser = lambda: True
app.launch = lambda url, caption: None
def check_assets(server):
    for path in app.ASSETS:
        conn = http.client.HTTPConnection(server.host, timeout=5)
        conn.request('GET', path)
        server.handle_request()
        response = conn.getresponse()
        assert response.status == 200 and response.read()
        conn.close()
app.WindowServer.serve_window = check_assets
app.main([])
assert pathlib.Path('guard.ok').exists()
"""

VSCODE = """
import os, sys, pathlib
from websockets.sync.server import serve
assert os.environ['MIMICQQ_PORTABLE'] == '1'
assert pathlib.Path(sys.executable).name.lower() == 'python.exe'
assert sys.argv[1:] == []
"""


def verify(archive, tmp):
    package = tmp / "MimicQQ"
    app = package / "resources"
    runtime = app / "runtime"
    with zipfile.ZipFile(archive) as source:
        source.extractall(tmp)
    assert {p.name for p in package.iterdir()} == {
        "MimicQQ.exe", "RestoreQQ.exe", "VSCode.exe", "使用说明.txt", "LICENSE", "resources"}
    assert (runtime / "LICENSE.txt").is_file()
    assert (runtime / "websockets-17.4.dist-info/licenses/LICENSE").is_file()
    assert not any(package.rglob("__pycache__"))
    env = dict(os.environ, PATH=str(Path(os.environ["SystemRoot"]) / "System32"),
               PYTHONHOME=str(tmp / "missing"), PYTHONPATH=str(tmp / "missing"))

    def run(*cmd):
        subprocess.run(cmd, cwd=tmp, env=env, timeout=25, check=True,
                       creationflags=subprocess.CREATE_NO_WINDOW)

    run(runtime / "python.exe", "-B", "-c", IMPORTS)
    worker = app / "worker.ps1"
    source = worker.read_text(encoding="utf-8-sig")
    marker = "while($null -ne ($line=[Console]::ReadLine()))"
    if source.count(marker) != 1:
        raise RuntimeError("Cannot isolate PowerShell dispatcher")
    worker.write_text(source.replace(marker, DISPATCH + marker), encoding="utf-8")
    (app / "window_guard.py").write_text(GUARD, encoding="utf-8")
    run(package / "RestoreQQ.exe")
    assert (app / "restore.ok").is_file()
    shutil.copyfile(app / "chat.py", app / "packed_chat.py")
    for exe, script, probe in (("MimicQQ", "chat", CHAT), ("VSCode", "bridge", VSCODE)):
        # Record probe failures without triggering an interactive launcher dialog.
        wrapper = f"""import pathlib, traceback
try:
    exec({probe!r})
except BaseException:
    pathlib.Path('failure.txt').write_text(traceback.format_exc(), encoding='utf-8')
else:
    pathlib.Path('{script}.ok').touch()
"""
        (app / (script + ".py")).write_text(wrapper, encoding="utf-8")
        run(package / (exe + ".exe"))
        if (app / "failure.txt").exists():
            raise AssertionError((app / "failure.txt").read_text(encoding="utf-8"))
        assert (app / (script + ".ok")).is_file()
    print("Portable launchers, isolated runtime, worker, guard and HTTP assets passed.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="开箱 测试 ", dir=Path(__file__).resolve().parents[1] / ".build") as folder:
        verify(Path(sys.argv[1]), Path(folder))
