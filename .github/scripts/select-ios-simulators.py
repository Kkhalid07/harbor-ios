"""Select concrete test destinations from the allocated runner's simctl output."""

import json
import os
import re
import sys


def version(value):
    return tuple(int(component) for component in value.split("."))


def main():
    sdk = version(os.environ["HARBOR_SIMULATOR_SDK"])
    devices = []
    for runtime, entries in json.load(sys.stdin)["devices"].items():
        match = re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-(26(?:-[0-9]+)+)", runtime)
        if not match:
            continue
        release = version(match[1].replace("-", "."))
        if release[:2] > sdk[:2]:
            continue
        devices.extend((release, entry) for entry in entries if entry["isAvailable"])

    preferred = ["iPhone 16 Pro", "iPhone 17 Pro", "iPhone 17"]
    families = ["iPhone"] if os.environ.get("TEST_FILTER") else ["iPhone", "iPad"]
    outputs = {}
    for family in families:
        candidates = [(release, entry) for release, entry in devices if entry["name"].startswith(family)]
        if not candidates:
            sys.exit(f"::error::No compatible iOS 26 {family} simulator for SDK {os.environ['HARBOR_SIMULATOR_SDK']}")
        release, device = max(candidates, key=lambda item: (
            item[0],
            -preferred.index(item[1]["name"]) if item[1]["name"] in preferred else -len(preferred),
        ))
        print(f"Using {device['name']} (iOS {'.'.join(map(str, release))})")
        outputs[f"{family.upper()}_SIMULATOR_UDID"] = device["udid"]

    with open(os.environ["GITHUB_ENV"], "a", encoding="utf-8") as output:
        for key, value in outputs.items():
            print(f"{key}={value}", file=output)


if __name__ == "__main__":
    main()