#!/usr/bin/env python3
"""Deterministic iOS Rime resource bundler for rime-lince-ios."""
import argparse
import fnmatch
import hashlib
import json
import re
import shutil
import tempfile
from pathlib import Path, PurePosixPath

from correction_prior import generate as generate_correction_prior

ROOT = Path(__file__).resolve().parents[1]
RIME_LINCE = ROOT / "RimeData/rime-lince"
RIME_PRELUDE = ROOT / "RimeData/rime-prelude"
RIME_IOS = ROOT / "RimeData/ios"
POLICY_PATH = ROOT / "RimeData/bundle-policy.json"

IOS_SCHEMAS = [
    "lince",
    "double_pinyin",
    "double_pinyin_flypy",
]
IOS_DOUBLE_PINYIN_SCHEMAS = (
    "double_pinyin",
    "double_pinyin_flypy",
)
IOS_DEPENDENCIES = [
    "melt_eng",
    "radical_pinyin",
    "radical_pinyin_double_pinyin",
    "radical_pinyin_flypy",
]
RETIRED_RESOURCE_PATHS = {
    "en_dicts/en.dict.yaml",
    "cn_dicts/hotwords.dict.yaml",
}
PREDICTION_RUNTIME = (
    "lince_prediction.yaml",
    "lua/lince_prediction.lua",
    "lua/lince_prediction_filter.lua",
    "lua/lince_prediction_fallback.lua",
    "lua/lince_prediction_learning.lua",
)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def encoded(value) -> bytes:
    return (json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n").encode("utf-8")


def safe_rel(path: str) -> bool:
    p = PurePosixPath(path)
    return bool(path) and not p.is_absolute() and "\\" not in path and ":" not in path and all(
        x not in ("", ".", "..") for x in path.split("/")
    )


def allowed_resource(path: str) -> bool:
    return (
        safe_rel(path)
        and path not in RETIRED_RESOURCE_PATHS
        and not any(x.startswith(".") or x in ("build", "sync") or x.endswith(".userdb") for x in path.split("/"))
        and not any(
            fnmatch.fnmatch(path, pattern)
            for pattern in (
                "*.custom.yaml",
                "*.log",
                "*.userdb*",
                "*.gram",
                "*.table.bin",
                "*.prism.bin",
                "*user.yaml",
                "*installation.yaml",
                "*t9.schema.yaml",
                "*lince_14jian.schema.yaml",
                "weasel*",
                "squirrel*",
            )
        )
    )


def without_sogou_hotwords(content: bytes) -> bytes:
    header, separator, body = content.decode("utf-8").partition("\n...")
    header, count = re.subn(r"(?m)^[ \t]+-[ \t]+cn_dicts/hotwords[ \t]*(?:#[^\n]*)?(?:\n|$)", "", header)
    if not separator or not re.search(r"(?m)^import_tables:\s*$", header) or count > 1:
        raise ValueError("Cannot locate Sogou hotwords import overlay target")
    return (header + separator + body).encode("utf-8")


def statistics_privacy(content: bytes) -> bytes:
    text = content.decode("utf-8")
    guard = """    -- iOS overlay: private/password input never enters uvv aggregates.
    if context:get_option("_no_learning") or context:get_option("private_mode") then
        reset_samples(env)
        env.last_input, env.committing = "", false
        return
    end
"""
    for signature in ("local function observe(context, env)\n", "local function record(context, env, text)\n"):
        if text.count(signature) != 1:
            raise ValueError("Cannot locate input statistics privacy overlay target")
        text = text.replace(signature, signature + guard)
    helper = (RIME_IOS / "input_statistics_snapshot.lua.inc").read_text()
    signature = "local function read_stats(env, day)\n"
    request = '    env.direct_connection = context.property_update_notifier:connect(function(ctx, property)\n'
    if text.count(signature) != 1 or text.count(request) != 1:
        raise ValueError("Cannot locate uvv snapshot overlay target")
    text = text.replace(signature, helper + "\n" + signature)
    text = text.replace(
        request,
        request
        + '''        if property == "lince_uvv_request" then
            if ctx:get_property(property) == "1" then android_statistics_snapshot(ctx, env) end
            return
        end
''',
    )
    return text.encode("utf-8")


def prediction_select_character(content: bytes) -> bytes:
    text = content.decode("utf-8")
    hook = (RIME_IOS / "prediction/select_character.lua.inc").read_text()
    anchor = '        context:set_property("lince_stats_commit", part1)\n'
    if text.count(anchor) != 1:
        raise ValueError("Prediction select_character overlay target changed")
    if hook in text:
        text = text.replace(hook, "", 1)
    return text.replace(anchor, anchor + hook, 1).encode("utf-8")


def add_prediction_assets(data: dict[str, bytes], schemas: list[str]):
    directory = RIME_IOS / "prediction"
    manifest = json.loads((directory / "manifest.json").read_bytes())
    for path, record in manifest["files"].items():
        if path in ("predict.db", "lince_prediction.reverse.bin"):
            content = (directory / path).read_bytes()
            if len(content) != record["bytes"] or sha256(content) != record["sha256"]:
                raise ValueError("Prediction asset checksum mismatch: " + path)
            dest = "lince-prediction-resources/keys.bin" if path == "lince_prediction.reverse.bin" else path
            data[dest] = content
    for path in PREDICTION_RUNTIME:
        data[path] = (directory / "runtime" / path).read_bytes()
    data["lua/select_character.lua"] = prediction_select_character(data["lua/select_character.lua"])
    for schema in schemas:
        path = schema + ".schema.yaml"
        if re.search(r"^__patch:", data[path].decode("utf-8"), re.M):
            raise ValueError("Prediction schema overlay target changed: " + schema)
        text, count = re.subn(
            r"(?m)(  - name: emoji\n    states: [^\n]+\n)    reset: 1\n",
            r"\1",
            data[path].decode("utf-8"),
        )
        if count != 1:
            raise ValueError("Emoji switch overlay target changed: " + schema)
        text += (
            "\n# iOS: activate prediction and retain scheme custom settings.\n"
            "__patch:\n  - lince_prediction:/patch\n"
            f"  - {schema}.custom:/patch?\n"
        )
        data[path] = text.encode("utf-8")


def add_correction_assets(data: dict[str, bytes], schemas: list[str]):
    data["lua/lince_correction_score.lua"] = (RIME_IOS / "lince_correction_score.lua").read_bytes()
    for schema in schemas:
        path = schema + ".schema.yaml"
        text, count = re.subn(
            r"(?m)^(    - uniquifier[^\n]*\n)",
            r"\1    - lua_filter@*lince_correction_score\n",
            data[path].decode("utf-8"),
        )
        if count != 1:
            raise ValueError("Correction filter overlay target changed: " + schema)
        data[path] = text.encode("utf-8")
    data["lince-correction-prior.bin"] = generate_correction_prior(data["cn_dicts/base.dict.yaml"])


def add_double_pinyin_preedit_assets(data: dict[str, bytes]):
    data["lua/double_pinyin_preedit.lua"] = (RIME_IOS / "double_pinyin_preedit.lua").read_bytes()
    for schema in IOS_DOUBLE_PINYIN_SCHEMAS:
        path = schema + ".schema.yaml"
        text = data[path].decode("utf-8")
        text, switches = re.subn(
            r"(?m)(  - name: ascii_mode\n    states:[^\n]*\n)",
            r"\1"
            + "  # iOS: shared saved option; unset means literal pressed codes.\n"
            + "  - name: double_pinyin_preedit\n    states: [原码, 拼音]\n",
            text,
        )
        text, filters = re.subn(
            r"(?m)^(    - lua_filter@\*lince_correction_score\n)",
            r"\1    - lua_filter@*double_pinyin_preedit\n",
            text,
        )
        if switches != 1 or filters != 1:
            raise ValueError("Double-pinyin preedit overlay target changed: " + schema)
        data[path] = text.encode("utf-8")


def add_wiki_notices(data: dict[str, bytes]):
    for path in ("cn_dicts/moegirl.dict.yaml", "cn_dicts/minecraft-cn.dict.yaml"):
        if path not in data:
            continue
        header, separator, body = data[path].partition(b"\n---\n")
        notice = (RIME_IOS / "notices" / (PurePosixPath(path).name + ".inc")).read_bytes()
        if separator and notice:
            data[path] = header + b"\n" + notice.rstrip(b"\n") + b"\n" + separator + body


def generate_bundle(output: Path, opencc_data_dir: Path | None = None):
    policy = json.loads(POLICY_PATH.read_text())
    paths = list(policy["rootFiles"]) + [s + ".schema.yaml" for s in IOS_SCHEMAS + IOS_DEPENDENCIES]
    for directory in policy["directories"]:
        paths += [p.relative_to(RIME_LINCE).as_posix() for p in (RIME_LINCE / directory).rglob("*") if p.is_file()]
    excluded = set(policy["excludedFiles"])

    data: dict[str, bytes] = {}
    for rel in sorted(set(paths) - excluded - set(PREDICTION_RUNTIME)):
        file = RIME_LINCE / rel
        if not allowed_resource(rel) or file.is_symlink() or not file.is_file():
            continue
        data[rel] = file.read_bytes()

    # Patch default.yaml
    default_text = data["default.yaml"].decode("utf-8")
    default_text, count = re.subn(
        r"(?m)^schema_list:\n(?:[ \t]+[^\n]*\n|\n)*",
        "schema_list:\n" + "".join(f"  - schema: {s}\n" for s in IOS_SCHEMAS) + "\n",
        default_text,
        count=1,
    )
    if count != 1:
        raise ValueError("Cannot locate schema_list in default.yaml")
    default_text = default_text.replace(
        "  save_options:\n",
        "  # iOS: seed defaults once; saved user choices take precedence.\n"
        "  initial_options:\n    prediction: true\n    emoji: true\n"
        "  save_options:\n    - ascii_mode\n    - prediction\n    - double_pinyin_preedit\n",
    )
    data["default.yaml"] = default_text.encode("utf-8")
    data["lince.dict.yaml"] = without_sogou_hotwords(data["lince.dict.yaml"])
    data["lua/input_statistics.lua"] = statistics_privacy(data["lua/input_statistics.lua"])
    add_prediction_assets(data, IOS_SCHEMAS)
    add_correction_assets(data, IOS_SCHEMAS)
    add_double_pinyin_preedit_assets(data)
    add_wiki_notices(data)

    # Shared files (rime-prelude + stroke-filter.tsv + optional opencc data)
    shared: dict[str, bytes] = {}
    for p in RIME_PRELUDE.glob("*.yaml"):
        if p.name != "default.yaml":
            shared[p.name] = p.read_bytes()
    if (RIME_IOS / "stroke-filter.tsv").is_file():
        shared["stroke-filter.tsv"] = (RIME_IOS / "stroke-filter.tsv").read_bytes()
    if opencc_data_dir and opencc_data_dir.is_dir():
        for p in sorted(opencc_data_dir.rglob("*")):
            if p.is_file():
                rel = "opencc/" + p.relative_to(opencc_data_dir).as_posix()
                shared[rel] = p.read_bytes()

    seed_only = set(policy.get("seedOnly", []))
    records = [
        {
            "path": path,
            "sha256": sha256(content),
            "size": len(content),
            "install": "seed" if path in seed_only else "managed",
        }
        for path, content in sorted(data.items())
    ]
    shared_records = [
        {
            "path": path,
            "sha256": sha256(content),
            "size": len(content),
        }
        for path, content in sorted(shared.items())
    ]

    manifest = {
        "formatVersion": 1,
        "resourceEpoch": policy["resourceEpoch"],
        "schemas": IOS_SCHEMAS,
        "dependencies": IOS_DEPENDENCIES,
        "defaultSchema": "lince",
        "files": records,
        "sharedFiles": shared_records,
    }
    manifest["contentSha256"] = sha256(encoded(manifest))

    output = output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix=".lince-ios-", dir=output.parent))
    try:
        for rel, content in data.items():
            dest = stage / "data" / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(content)
        for rel, content in shared.items():
            dest = stage / "shared" / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(content)
        (stage / "manifest.json").write_bytes(encoded(manifest))
        backup = output.parent / f".{output.name}.bak-{stage.name}"
        moved_existing = False
        if output.exists():
            output.rename(backup)
            moved_existing = True
        try:
            stage.rename(output)
        except Exception:
            if moved_existing and backup.exists() and not output.exists():
                backup.rename(output)
            raise
        if moved_existing and backup.exists():
            shutil.rmtree(backup)
    finally:
        if stage.exists():
            shutil.rmtree(stage)

    total_bytes = sum(r["size"] for r in records) + sum(r["size"] for r in shared_records)
    print(f"Generated iOS RimeBundle: {len(records)} data files + {len(shared_records)} shared files ({total_bytes / 1024 / 1024:.2f} MiB), digest={manifest['contentSha256'][:12]}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "LinceApp/Resources/RimeBundle")
    parser.add_argument("--opencc-data", type=Path, default=ROOT / "Native/librime-ios/opencc-data")
    parser.add_argument("--sync-upstream", action="store_true", help="Pull latest main from LIPiston/rime-lince before bundling")
    args = parser.parse_args()
    if args.sync_upstream:
        import subprocess
        subprocess.run(["git", "-C", str(RIME_LINCE), "fetch", "--depth", "1", "origin", "main"], check=True)
        subprocess.run(["git", "-C", str(RIME_LINCE), "checkout", "FETCH_HEAD"], check=True)
    opencc_dir = args.opencc_data if args.opencc_data and args.opencc_data.is_dir() else None
    generate_bundle(args.output, opencc_dir)


if __name__ == "__main__":
    main()
