"""Prepare or verify the one-device configuration, run from the source tree."""
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
CONFIG = Path(".config")
LINE = re.compile(r"^(?:# )?(CONFIG_[^ =]+)(=.*| is not set)$")


def settings(path):
    for line in path.read_text().splitlines():
        match = LINE.match(line)
        if match:
            yield match[1], match[2]


def required():
    for name in ("q3000.config", "q3000-overlay.config"):
        yield from settings(HERE / name)


def packages():
    return {key[len("CONFIG_PACKAGE_"):] for key, val in required()
            if key.startswith("CONFIG_PACKAGE_") and val == "=y"}


def prepare():
    # Preserve MTK driver choices. Remove other profiles and per-device rootfs.
    config = {k: v for k, v in settings(Path("defconfig/mt7981-ax3000.config"))
              if not k.startswith("CONFIG_TARGET_DEVICE_") and k not in (
                  "CONFIG_TARGET_MULTI_PROFILE", "CONFIG_TARGET_PER_DEVICE_ROOTFS")}
    config.update(required())
    CONFIG.write_text("".join(("# " if v == " is not set" else "") + k + v + "\n"
                              for k, v in config.items()))


def check():
    config = dict(settings(CONFIG))
    errors = []
    for key, value in required():
        actual = config.get(key, " is not set")
        if value != actual:
            errors.append(f"{key} expected{value}, got{actual}")
    for name in ("CONFIG_TARGET_MULTI_PROFILE", "CONFIG_TARGET_PER_DEVICE_ROOTFS"):
        if config.get(name) == "=y":
            errors.append(f"{name} should be off")
    if errors:
        raise SystemExit("\n".join(errors))
    print(f"Q3000 configuration verified: {len(packages())} built-in packages")


if __name__ == "__main__":
    if sys.argv[1:] == ["prepare"]:
        prepare()
    elif sys.argv[1:] == ["check"]:
        check()
    elif len(sys.argv) == 3 and sys.argv[1] == "manifest":
        installed = {line.split()[0] for line in Path(sys.argv[2]).read_text().splitlines()
                     if line.strip()}
        missing = packages() - installed
        conflict = installed & {"wifi-profile", "luci-app-mtk"}
        if missing or conflict:
            raise SystemExit(f"Missing: {sorted(missing)}, conflicts: {sorted(conflict)}")
        print(f"Manifest verified: {len(packages())} required packages")
    else:
        raise SystemExit("usage: configure.py prepare|check|manifest FILE")
