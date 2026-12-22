"""nixpkgs' fetch-cargo-vendor-util, with a manifest fallback bolted on.

The upstream helper locates a crate inside a fetched git tree by asking
`cargo metadata`. Cargo refuses some upstream workspaces outright — a member
overriding an inherited `default-features` is enough — so `gpui-kit` (NyaTerm
2.1.2 depends on it) comes back with no manifest and vendoring stops with

    Exception: Couldn't find manifest for crate gpui-base inside …

The crate itself builds fine; only that metadata query is unhappy. Instead of
patching the helper's source, this wrapper loads it and swaps in a
`get_manifest_metadata` that falls back to reading the crate's own manifest.
Everything else stays upstream's code, so it does not care about line numbers,
hunk contexts, or which nixpkgs channel it runs against.

Invoked exactly like the upstream helper:

    fetch-cargo-vendor-util create-vendor-staging | create-vendor …
"""

import runpy
import subprocess
import sys
import tomllib
from pathlib import Path

UPSTREAM = "@upstream@"


def toml_manifest_metadata(manifest_path) -> dict:
    """What `cargo metadata --no-deps` would report, read straight from TOML."""
    manifest_path = Path(manifest_path)
    with open(manifest_path, "rb") as handle:
        package = tomllib.load(handle).get("package") or {}

    workspace_root = manifest_path.parent
    for candidate in manifest_path.parent.parents:
        root_manifest = candidate / "Cargo.toml"
        if not root_manifest.is_file():
            continue
        try:
            with open(root_manifest, "rb") as handle:
                if "workspace" in tomllib.load(handle):
                    workspace_root = candidate
                    break
        except Exception:
            continue

    return {
        "packages": [
            {"name": package.get("name"), "manifest_path": str(manifest_path)}
        ],
        "workspace_root": str(workspace_root),
    }


def main() -> None:
    # Keep argv[0] pointing at the upstream script: runpy names the module from
    # it, and the helper reads its subcommand from argv[1].
    argv = sys.argv
    sys.argv = [UPSTREAM] + argv[1:]

    module = runpy.run_path(UPSTREAM, run_name="fetch_cargo_vendor_util")
    original = module["get_manifest_metadata"]

    def get_manifest_metadata(manifest_path):
        try:
            return original(manifest_path)
        except subprocess.CalledProcessError:
            return toml_manifest_metadata(manifest_path)

    # The subcommands resolve names from `main`'s globals, which is the loaded
    # module's own namespace, so install the replacement there.
    main_globals = module["main"].__globals__
    main_globals["get_manifest_metadata"] = get_manifest_metadata
    module["main"]()


if __name__ == "__main__":
    main()
