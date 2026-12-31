"""Build the offline x64 distribution. Requires Windows and Python 3.11+."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from bridge import APP_VERSION

BUILD = ROOT / ".build"
DIST = ROOT / "dist"
NAME = f"MimicQQ-v{APP_VERSION}-win-x64.zip"
PACKAGES = (
    ("https://www.python.org/ftp/python/3.14.6/python-3.14.6-embed-amd64.zip",
     "df901e84a896ff1ee720ad03377e0c8d8c2244fda79808aeeaff6316df1cb75c"),
    ("https://files.pythonhosted.org/packages/eb/27/9db924cb0dbf22eade78d98fbae77790f9bf6bc729e6ab29aef9d68e4156/websockets-17.4-py3-none-any.whl",
     "c6bd2c9781915592b209160d0f017d4c7c82ad53075e6b0c24d2a89299e7f9e9"),
)
RESOURCES = ("bridge.py", "chat.py", "window_guard.py", "worker.ps1",
             "AttachmentPaste.cs", "PictureThumbnail.cs",
             "chat/index.html", "chat/app.js", "chat/style.css")


def run(*cmd, cwd=ROOT):
    subprocess.run(cmd, cwd=cwd, check=True)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def install_runtime(runtime, offline):
    cache = BUILD / "downloads"
    cache.mkdir(exist_ok=True)
    for url, expected in PACKAGES:
        file = cache / url.rsplit("/", 1)[1]
        if not file.exists() or digest(file) != expected:
            if offline:
                raise RuntimeError(f"Missing or unverified offline dependency: {file.name}")
            print(f"Downloading {file.name}", flush=True)
            part = runtime.parent / (file.name + ".part")
            with urllib.request.urlopen(url, timeout=60) as response, part.open("wb") as stream:
                shutil.copyfileobj(response, stream)
            if digest(part) != expected:
                raise RuntimeError(f"SHA256 mismatch: {file.name}")
            part.replace(file)
        with zipfile.ZipFile(file) as package:
            package.extractall(runtime)
    # Explicit isolated import paths, relative to the bundled Python DLL.
    (runtime / "python314._pth").write_text("python314.zip\n.\n..\n", encoding="ascii")


def compile_launchers(stage, package):
    compiler = Path(os.environ["SystemRoot"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
    options = (compiler, "/nologo", "/platform:x64", "/optimize+", "/codepage:65001")
    icon_tool = stage / "BuildIcon.exe"
    icon = stage / "MimicQQ.ico"
    run(*options, "/r:System.Drawing.dll", f"/out:{icon_tool}", ROOT / "scripts/BuildIcon.cs")
    run(icon_tool, icon)
    version = stage / "Version.cs"
    version.write_text(f'[assembly: System.Reflection.AssemblyVersion("{APP_VERSION}.0")]\n'
                       f'[assembly: System.Reflection.AssemblyFileVersion("{APP_VERSION}.0")]\n', encoding="ascii")
    for exe, mode in (("MimicQQ", "CHAT"), ("RestoreQQ", "RESTORE"), ("VSCode", "VSCODE")):
        target = "exe" if mode == "VSCODE" else "winexe"
        run(*options, "/r:System.Windows.Forms.dll", f"/target:{target}", f"/define:{mode}",
            f"/win32icon:{icon}", f"/out:{package / (exe + '.exe')}", version, ROOT / "scripts/Launcher.cs")


def build(stage, offline):
    package = stage / "MimicQQ"
    app = package / "resources"
    runtime = app / "runtime"
    runtime.mkdir(parents=True)
    install_runtime(runtime, offline)
    compile_launchers(stage, package)
    for name in RESOURCES:
        (app / name).parent.mkdir(exist_ok=True)
        shutil.copyfile(ROOT / name, app / name)
    shutil.copyfile(ROOT / "LICENSE", package / "LICENSE")
    guide = (ROOT / "scripts/使用说明.txt").read_text(encoding="utf8")
    (package / "使用说明.txt").write_text(guide.format(version=APP_VERSION), encoding="utf-8-sig")

    print("Running offline tests with embedded Python...", flush=True)
    for name in ("bridge", "chat", "paging", "window"):
        run(runtime / "python.exe", "-B", ROOT / f"tests/test_{name}.py")
    ps = ("powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass")
    # Windows PowerShell otherwise reads the non-ASCII test strings as ANSI.
    run(*ps, "-Command", ". ([ScriptBlock]::Create([IO.File]::ReadAllText((Resolve-Path 'tests/test_names.ps1'))))")
    for name in ("dpi", "focus", "thumbnail", "attachment_formats"):
        run(*ps, "-File", ROOT / f"tests/test_{name}.ps1")
    archive = stage / NAME
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as output:
        for file in sorted(package.rglob("*")):
            if file.is_file():
                output.write(file, file.relative_to(stage))
    run(sys.executable, "-B", ROOT / "tests/test_release.py", archive)
    checksum = stage / (NAME + ".sha256")
    checksum.write_text(f"{digest(archive)}  {NAME}\n", encoding="ascii")
    DIST.mkdir(exist_ok=True)
    archive.replace(DIST / archive.name)
    checksum.replace(DIST / checksum.name)
    print("Verified:", DIST / NAME, flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--offline", action="store_true", help="Require verified local dependencies")
    args = parser.parse_args()
    if sys.platform != "win32" or sys.version_info < (3, 11):
        parser.error("Build on Windows with Python 3.11+")
    BUILD.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=BUILD) as work:
        build(Path(work), args.offline)
