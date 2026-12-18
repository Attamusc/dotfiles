import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
import tarfile
import tempfile

installer = Path(sys.argv[1])
platform = sys.argv[2]
source = installer.read_text()
version = re.search(r"^version=(\d+\.\d+\.\d+)$", source, re.M)[1]
sha = re.search(r"^sha256=([a-f0-9]{64})$", source, re.M)[1]
url = f"https://github.com/earendil-works/pi/releases/download/v{version}/pi-{platform}.tar.gz"

with tempfile.TemporaryDirectory() as work:
    work = Path(work)
    stub = work / "bin"
    stub.mkdir()
    download_log = work / "download.log"
    archive = work / "mock.tar.gz"
    package = work / "pi"
    package.mkdir()
    executable = package / "pi"
    executable.write_text(
        f'#!/bin/sh\n[ "$1" = --version ] && [ -n "$PI_CODING_AGENT_DIR" ] || exit 91\nprintf "%s\\n" {version}\n'
    )
    executable.chmod(0o755)
    (package / "asset").write_text("mock runtime asset\n")
    with tarfile.open(archive, "w:gz") as tar:
        tar.add(package, arcname="pi")
    checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
    good = work / "install.sh"
    good.write_text(source.replace(sha, checksum, 1))
    curl = stub / "curl"
    curl.write_text(
        '#!/bin/sh\n[ "$1 $2 $3 $4" = "-fsSL --retry 2 -o" ] || exit 92\n'
        '[ "$6" = "$FIXTURE_URL" ] || exit 93\nprintf "%s\\n" "$6" >>"$FIXTURE_LOG"\n'
        'cp "$FIXTURE_ARCHIVE" "$5"\n'
    )
    curl.chmod(0o755)
    env = dict(os.environ, PATH=f"{stub}:{os.environ['PATH']}", FIXTURE_URL=url,
               FIXTURE_LOG=str(download_log), FIXTURE_ARCHIVE=str(archive))

    def run(script, home, ok=True):
        home.mkdir(exist_ok=True)
        result = subprocess.run(["bash", script], env=dict(env, HOME=str(home)),
                                capture_output=True, text=True, timeout=15)
        assert (result.returncode == 0) == ok, (result.returncode, result.stdout, result.stderr)
        return result.stdout + result.stderr

    if platform.startswith('darwin'):
        mac = work / 'manual'
        manual = mac / '.local/bin/pi'
        manual.parent.mkdir(parents=True)
        manual.symlink_to(executable)
        assert 'Keeping manually installed' in run(installer, mac)
        assert manual.readlink() == executable and not download_log.exists()

    bad = work / "bad"
    assert "FAILED" in run(installer, bad, ok=False)
    assert not (bad / ".local/bin/pi").exists()
    assert not list((bad / ".local/share/pi-native").iterdir())

    home = work / platform
    link = home / ".local/bin/pi"
    dest = home / ".local/share/pi-native" / version
    run(good, home)
    run(good, home)
    assert link.is_symlink() and link.readlink() == dest / "pi"
    assert (dest / "asset").read_text() == "mock runtime asset\n"
    assert (dest / ".release-sha256").read_text().strip() == checksum
    assert download_log.read_text().splitlines() == [url, url], "repeat install downloaded again"
    assert list(dest.parent.iterdir()) == [dest], "installer left staging files"

    (dest / '.release-sha256').write_text('wrong digest\n')
    assert 'unverified Pi install' in run(good, home, ok=False)
    assert link.readlink() == dest / 'pi'

    link.unlink()
    link.write_text("unrelated executable\n")
    assert "Refusing to replace existing Pi executable" in run(good, home, ok=False)
    assert link.read_text() == "unrelated executable\n"
    assert download_log.read_text().splitlines() == [url, url]
