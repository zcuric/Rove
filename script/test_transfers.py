#!/usr/bin/env python3
"""Exercise Rove on private APFS and exFAT mounts with generated music files.

No existing drive, image or mount path can be supplied. The test target and
the cleanup routine both verify that the mount belongs to a disk image.
"""
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[1]
HDIUTIL = "/usr/bin/hdiutil"


def is_ours(image, mount):
    raw = subprocess.check_output([HDIUTIL, "info", "-plist"])
    for item in plistlib.loads(raw)["images"]:
        path = item.get("image-path")
        if path and Path(path).resolve() == image:
            return any(row.get("mount-point") == str(mount) for row in item["system-entities"])
    return False


def verify_volume(kind, directory):
    image = directory / f"{kind}.sparseimage"
    mount = Path("/Volumes") / f"RoveTransferLab-{uuid.uuid4()}"
    if image.exists() or mount.exists() or mount.is_symlink():
        raise FileExistsError("Expected new paths for a disposable test")
    subprocess.run([
        HDIUTIL, "create", "-fs", kind, "-size", "320m", "-type", "SPARSE",
        "-volname", f"QA{kind}", str(image),
    ], check=True)
    subprocess.run([
        HDIUTIL, "attach", "-nobrowse", "-noautoopen", "-mountpoint", str(mount), str(image),
    ], check=True)
    try:
        if not is_ours(image, mount):
            raise RuntimeError("The test mount does not belong to this image")
        test = subprocess.run(
            [str(ROOT / "script/swift_macos.sh"), "test", "-c", "release", "--filter", "VolumeTransferTests"],
            cwd=ROOT, env=dict(os.environ, ROVE_COPY_VOLUME=str(mount)),
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        )
        print(test.stdout, flush=True)
        test.check_returncode()
        if "skipped" in test.stdout.lower() or not re.search(
            r"Executed [1-9]\d* tests?, with 0 failures", test.stdout
        ):
            raise RuntimeError("Expected the complete live volume tests to execute")
    finally:
        if not is_ours(image, mount):
            raise RuntimeError(f"Mount changed. Left the image at {image}.")
        subprocess.run([HDIUTIL, "detach", str(mount)], check=True)
    image.unlink()


if __name__ == "__main__":
    base = ROOT / ".build"
    base.mkdir(exist_ok=True)
    directory = Path(tempfile.mkdtemp(prefix="RoveVolumes.", dir=base)).resolve()
    for kind in ("APFS", "ExFAT"):
        verify_volume(kind, directory)
    directory.rmdir()
