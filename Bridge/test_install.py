"""Exercise the release in a disposable HOME without sending tools/call."""
from pathlib import Path
import json
import os
import plistlib
import subprocess
import sys
import tempfile
import signal
sys.dont_write_bytecode = True
from catalog import discover

root = Path(__file__).resolve().parents[1]
signal.alarm(120)
with tempfile.TemporaryDirectory(prefix="Duo QA ") as temp:
    home = Path(temp).resolve()
    target = home / ".local/share/logic-pro-mcp-duo"
    os.environ["HOME"] = str(home)
    fake = home / "Logic Test.app"
    info = fake / "Contents/Info.plist"
    info.parent.mkdir(parents=True)

    def app(ver, bid):
        info.write_bytes(plistlib.dumps(dict(CFBundleShortVersionString=ver, CFBundleIdentifier=bid)))

    def run(*args, ok=True):
        p = subprocess.run(["/bin/zsh", *args], cwd=root, capture_output=True, text=True, timeout=25)
        if (p.returncode == 0) != ok:
            raise AssertionError((args, p.stdout, p.stderr))

    app("11.2","com.apple.logic10")
    run("Install.command","--app",str(fake),ok=False)
    app("13.0.1","org.example.notLogic")
    run("Install.command","--app",str(fake),ok=False)
    assert not target.exists()
    for major, ver, bid in [("12","12.3","com.apple.logic10"),("13","13.0.1","com.apple.mobilelogic")]:
        app(ver, bid)
        run("Install.command","--check","--app",str(fake))
        run("Install.command","--app",str(fake))
        assert (target/".duo-v1").read_text().strip() == major
        assert (target/"bundle-id").read_text().strip() == bid
        expected = json.loads((root/"Bridge"/("catalog-"+major+".json")).read_bytes())
        assert ("read_saved_notes" in json.dumps(expected)) == (major == "12")
        project = next(t for t in expected["tools/list"]["tools"] if t["name"] == "logic_project")
        for command in ("live_status", "automation_set_live", "cc_set_live"):
            assert (command in project["description"]) == (major == "12"), (major, command)
        for entry in ("logic-pro-mcp", "logic-pro-on-demand"):
            config = json.loads((target/(entry+".json")).read_bytes())
            cmd = config["mcpServers"]["logic_pro"]["command"]
            assert cmd == str(target/entry)
            assert 'command = "'+cmd+'"' in (target/(entry+".toml")).read_text()
            actual = discover(cmd)
            assert len(actual["tools/list"]["tools"]) == 10
            assert actual["tools/list"] == expected["tools/list"]
            print(major,entry,"OK",flush=True)
    assert len(list(target.parent.glob("logic-pro-mcp-duo-backup.*/previous/.duo-v1"))) == 1
    run("Install.command","--logic","14",ok=False)
    assert (target/".duo-v1").read_text().strip()=="13"
    run("Uninstall.command")
    assert not target.exists()
    assert len(list(target.parent.glob("logic-pro-mcp-duo-removed.*/previous/.duo-v1"))) == 1
    print("Selection, validation, backup and uninstall OK")
