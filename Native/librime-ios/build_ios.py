#!/usr/bin/env python3
"""Build Rime.xcframework (iOS device, iOS simulator, and macOS host) from pinned sources."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import time
import urllib.request

HERE = Path(__file__).resolve().parent
LOCK = HERE / "sources.lock.json"
LIBRIME_REPO = "https://github.com/SandyYuR/librime.git"
LIBRIME_COMMIT = "a0d695cce223efb8ee21b8f14cf08fbbb507bcbe"

RIME_LINK_DEPENDENCIES = ("leveldb", "lua", "marisa", "opencc", "yaml-cpp")
LIB_FILENAMES = {
    "librime": "librime.a",
    "leveldb": "libleveldb.a",
    "lua": "liblua_static.a",
    "marisa": "libmarisa.a",
    "opencc": "libopencc.a",
    "yaml-cpp": "libyaml-cpp.a",
}

PLATFORMS = {
    "macos": {
        "sysroot": "macosx",
        "arch": "arm64",
        "deployment_target": "14.0",
        "cmake_system": None,
    },
    "iphonesimulator": {
        "sysroot": "iphonesimulator",
        "arch": "arm64",
        "deployment_target": "17.0",
        "cmake_system": "iOS",
    },
    "iphoneos": {
        "sysroot": "iphoneos",
        "arch": "arm64",
        "deployment_target": "17.0",
        "cmake_system": "iOS",
    },
}


def run(*args, **kwargs):
    cmd = [str(a) for a in args]
    print("+", " ".join(cmd), flush=True)
    subprocess.run(cmd, check=True, **kwargs)


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def download(item: dict, cache: Path) -> Path:
    target = cache / item["sha256"]
    if target.exists() and sha256(target) == item["sha256"]:
        return target
    for attempt in range(4):
        temporary = cache / f".tmp-{item['sha256']}"
        try:
            print(f"Downloading {item['url']}...", flush=True)
            run("curl", "-fsSL", "--retry", "2", "--connect-timeout", "30", "-o", temporary, item["url"])
            if sha256(temporary) != item["sha256"]:
                raise ValueError(f"Checksum mismatch for {item['url']}")
            temporary.replace(target)
            return target
        except Exception:
            temporary.unlink(missing_ok=True)
            if attempt == 3:
                raise
            time.sleep(2 ** attempt)


def apply_locked_patch(target: Path, patch_path: Path, expected_sha: str):
    content = patch_path.read_bytes().replace(b"\r\n", b"\n")
    if hashlib.sha256(content).hexdigest() != expected_sha:
        raise ValueError(f"Patch checksum mismatch: {patch_path.name}")
    with tempfile.TemporaryDirectory(prefix="rime-patch-") as tmp:
        normalized = Path(tmp) / patch_path.name
        normalized.write_bytes(content)
        env = dict(os.environ, GIT_CEILING_DIRECTORIES=str(target.parent))
        run("git", "-c", "core.autocrlf=false", "apply", "--check", normalized, cwd=target, env=env)
        run("git", "-c", "core.autocrlf=false", "apply", normalized, cwd=target, env=env)


def patch_lua_for_ios(lua_dir: Path):
    """Lua 5.4.9 natively supports LUA_USE_IOS; disable popen in liolib.c on iOS."""
    liolib = lua_dir / "src/liolib.c"
    iotext = liolib.read_text()
    marker = "/* RIME_IOS_PATCHED */"
    if marker not in iotext:
        old_io = "#if defined(LUA_USE_POSIX)"
        new_io = (
            f"{marker}\n"
            "#if defined(LUA_USE_POSIX) && !defined(LUA_USE_IOS)"
        )
        if old_io in iotext:
            liolib.write_text(iotext.replace(old_io, new_io, 1))


def prepare_source(name: str, item: dict, sources: Path, cache: Path, patches: bool = True) -> Path:
    target = sources / name
    key = hashlib.sha256(json.dumps([item, patches, "ios-v1"], sort_keys=True).encode()).hexdigest()
    stamp = target / ".ios-source"
    if target.exists():
        if stamp.is_file() and stamp.read_text() == key:
            return target
        shutil.rmtree(target)

    with tempfile.TemporaryDirectory(dir=sources) as tmp:
        with tarfile.open(download(item, cache)) as archive:
            archive.extractall(tmp, filter="data")
        roots = list(Path(tmp).iterdir())
        if len(roots) != 1 or not roots[0].is_dir():
            raise ValueError(f"Expected single root directory in {name}")
        shutil.move(str(roots[0]), str(target))

    if patches:
        for patch in item.get("patches", []):
            if patch["file"] == "opencc-host.patch":
                continue
            apply_locked_patch(target, HERE / "patches" / patch["file"], patch["sha256"])
        if name == "lua":
            patch_lua_for_ios(target)

    stamp.write_text(key)
    return target


def prepare_boost_headers(boost_src: Path, include_dir: Path, source_sha: str):
    stamp = include_dir / ".ios-source"
    if stamp.exists() and stamp.read_text() == source_sha:
        return
    if include_dir.exists():
        shutil.rmtree(include_dir)
    include_dir.mkdir(parents=True)
    for d in sorted((boost_src / "libs").rglob("include/boost")):
        shutil.copytree(d, include_dir / "boost", dirs_exist_ok=True)
    stamp.write_text(source_sha)


def prepare_librime(librime_src: Path | None, sources: Path, prepared: dict) -> Path:
    core = sources / "librime"
    stamp = core / ".ios-source"
    key = f"{LIBRIME_COMMIT}-ios-v1"
    if core.exists() and stamp.exists() and stamp.read_text() == key:
        return core
    if core.exists():
        shutil.rmtree(core)

    if librime_src and (librime_src / ".git").exists():
        with tempfile.TemporaryFile() as out:
            run("git", "-C", librime_src, "archive", LIBRIME_COMMIT, stdout=out)
            out.seek(0)
            core.mkdir(parents=True)
            with tarfile.open(fileobj=out) as archive:
                archive.extractall(core, filter="data")
    else:
        run("git", "clone", "--depth", "1", LIBRIME_REPO, core)
        run("git", "-C", core, "fetch", "--depth", "1", "origin", LIBRIME_COMMIT)
        run("git", "-C", core, "checkout", LIBRIME_COMMIT)

    for dep_name, plugin_subdir in (
        ("librime-lua", "lua"),
        ("librime-octagram", "octagram"),
        ("librime-predict", "predict"),
    ):
        dest = core / "plugins" / plugin_subdir
        if dest.exists() or dest.is_symlink():
            if dest.is_symlink() or dest.is_file():
                dest.unlink()
            else:
                shutil.rmtree(dest)
        dest.symlink_to(prepared[dep_name], target_is_directory=True)

    stamp.write_text(key)
    return core


def cmake_build(source: Path, build_dir: Path, prefix: Path, jobs: int, flags: list[str], targets: list[str] = (), install: bool = True):
    env = dict(os.environ, GIT_CEILING_DIRECTORIES=str(source.parent))
    run(
        "cmake", "-S", source, "-B", build_dir,
        "-DCMAKE_BUILD_TYPE=Release",
        "-DCMAKE_POSITION_INDEPENDENT_CODE=ON",
        f"-DCMAKE_INSTALL_PREFIX={prefix.as_posix()}",
        "-DCMAKE_INSTALL_LIBDIR=lib",
        *flags,
        env=env,
    )
    build_cmd = ["cmake", "--build", build_dir, "--parallel", str(jobs)]
    if targets:
        build_cmd += ["--target", *targets]
    run(*build_cmd, env=env)
    if install:
        run("cmake", "--install", build_dir, env=env)


def platform_cmake_flags(platform_name: str) -> list[str]:
    cfg = PLATFORMS[platform_name]
    sdk_path = subprocess.check_output(["xcrun", "--sdk", cfg["sysroot"], "--show-sdk-path"], text=True).strip()
    flags = [
        f"-DCMAKE_OSX_SYSROOT={sdk_path}",
        f"-DCMAKE_OSX_ARCHITECTURES={cfg['arch']}",
        f"-DCMAKE_OSX_DEPLOYMENT_TARGET={cfg['deployment_target']}",
        "-DBUILD_SHARED_LIBS=OFF",
        "-DCMAKE_CXX_STANDARD=17",
        "-DCMAKE_CXX_FLAGS=-DBOOST_ALL_NO_EMBEDDED_GDB_SCRIPTS -fvisibility=hidden",
        "-DCMAKE_C_FLAGS=-fvisibility=hidden",
    ]
    if cfg["cmake_system"]:
        flags += [
            f"-DCMAKE_SYSTEM_NAME={cfg['cmake_system']}",
            "-DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY",
            "-DCMAKE_C_FLAGS=-fvisibility=hidden -DLUA_USE_IOS",
        ]
    return flags


def build_platform(platform_name: str, core: Path, prepared: dict, boost_root: Path, work: Path, jobs: int) -> tuple[Path, Path]:
    product = work / "product" / platform_name
    product.mkdir(parents=True, exist_ok=True)
    common = platform_cmake_flags(platform_name)

    dep_flags = {
        "yaml-cpp": ["-DYAML_CPP_BUILD_CONTRIB=OFF", "-DYAML_CPP_BUILD_TESTS=OFF", "-DYAML_CPP_BUILD_TOOLS=OFF"],
        "leveldb": [
            "-DLEVELDB_BUILD_TESTS=OFF",
            "-DLEVELDB_BUILD_BENCHMARKS=OFF",
            "-DLEVELDB_INSTALL=ON",
            "-DHAVE_CRC32C=0",
            "-DHAVE_SNAPPY=0",
            "-DHAVE_ZSTD=0",
            "-DHAVE_TCMALLOC=0",
        ],
        "marisa": ["-DBUILD_TESTING=OFF", "-DENABLE_TOOLS=OFF"],
        "lua": [],
        "opencc": [
            "-DSHARE_INSTALL_PREFIX=share",
            "-DINCLUDE_INSTALL_DIR=include",
            "-DSYSCONF_INSTALL_DIR=etc",
            "-DLIB_INSTALL_DIR=lib",
            "-DBUILD_DOCUMENTATION=OFF",
            "-DBUILD_PYTHON=OFF",
            "-DBUILD_OPENCC_JIEBA_PLUGIN=OFF",
            "-DENABLE_GTEST=OFF",
            "-DENABLE_BENCHMARK=OFF",
            "-DUSE_SYSTEM_MARISA=ON",
            f"-DMarisa_DIR={(product / 'marisa/lib/cmake/Marisa').as_posix()}",
            "-DUSE_SYSTEM_PYBIND11=OFF",
            "-DUSE_SYSTEM_RAPIDJSON=OFF",
            "-DUSE_SYSTEM_TCLAP=OFF",
        ],
    }

    for name in ("yaml-cpp", "leveldb", "marisa", "lua", "opencc"):
        stamp = product / name / ".built"
        if stamp.exists():
            print(f"Skipping already built {platform_name}/{name}", flush=True)
            continue
        cmake_build(
            prepared[name],
            work / "cmake" / platform_name / name,
            product / name,
            jobs,
            common + dep_flags[name],
        )
        stamp.write_text("ok")

    rime_stamp = product / "librime" / ".built"
    if not rime_stamp.exists():
        roots = ";".join([boost_root.as_posix(), *((product / name).as_posix() for name in RIME_LINK_DEPENDENCIES)])
        rime_flags = common + [
            "-DBUILD_STATIC=ON",
            "-DBUILD_MERGED_PLUGINS=ON",
            "-DBUILD_TEST=OFF",
            "-DBUILD_TOOLS=OFF",
            "-DENABLE_LOGGING=ON",
            "-DALSO_LOG_TO_STDERR=ON",
            f"-DCMAKE_FIND_ROOT_PATH={roots}",
            f"-DCMAKE_PREFIX_PATH={roots}",
            "-DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH",
            "-DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH",
            "-DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH",
            f"-DBoost_INCLUDE_DIR={(boost_root / 'include').as_posix()}",
            "-DBoost_NO_BOOST_CMAKE=ON",
        ]
        cmake_build(
            core,
            work / "cmake" / platform_name / "librime",
            product / "librime",
            jobs,
            rime_flags,
            targets=["rime-static"],
        )
        rime_stamp.write_text("ok")

    # Combine librime.a + all static dependencies into a single libRime.a
    combined_dir = product / "combined"
    combined_dir.mkdir(parents=True, exist_ok=True)
    combined_lib = combined_dir / "libRime.a"
    archives = [product / "librime/lib/librime.a"] + [
        product / dep / "lib" / LIB_FILENAMES[dep] for dep in RIME_LINK_DEPENDENCIES
    ]
    run("libtool", "-static", "-o", combined_lib, *archives)

    headers_dir = combined_dir / "Headers"
    if headers_dir.exists():
        shutil.rmtree(headers_dir)
    headers_dir.mkdir(parents=True)
    for hdr in ("rime_api.h", "rime_levers_api.h"):
        src_hdr = product / "librime/include" / hdr
        if src_hdr.exists():
            shutil.copy2(src_hdr, headers_dir / hdr)
    # Also copy rime_api.h from core/src if not installed
    if not (headers_dir / "rime_api.h").exists():
        shutil.copy2(core / "src/rime_api.h", headers_dir / "rime_api.h")
    if not (headers_dir / "rime_levers_api.h").exists():
        shutil.copy2(core / "src/rime_levers_api.h", headers_dir / "rime_levers_api.h")

    (headers_dir / "module.modulemap").write_text(
        'module Rime {\n'
        '    header "rime_api.h"\n'
        '    header "rime_levers_api.h"\n'
        '    export *\n'
        '}\n'
    )
    return combined_lib, headers_dir


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platforms", nargs="+", default=["macos", "iphonesimulator", "iphoneos"], choices=list(PLATFORMS.keys()))
    parser.add_argument("--work", type=Path, default=HERE / "work")
    parser.add_argument("--cache", type=Path, default=Path.home() / ".cache/rime-ios-sources")
    parser.add_argument("--librime-src", type=Path, default=None, help="Optional existing SandyYuR/librime git checkout")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    parser.add_argument("--output", type=Path, default=HERE / "Rime.xcframework")
    parser.add_argument("--opencc-data-output", type=Path, default=HERE / "opencc-data")
    parser.add_argument("--opencc-data-only", action="store_true", help="Only build host OpenCC data files")
    parser.add_argument("--download-only", action="store_true", help="Only download locked source archives into cache")
    args = parser.parse_args()

    lock = json.loads(LOCK.read_text())
    work = args.work.resolve()
    cache = args.cache.resolve()
    sources = work / "sources"
    for d in (work, cache, sources):
        d.mkdir(parents=True, exist_ok=True)

    needed = ("yaml-cpp", "leveldb", "marisa", "lua", "opencc", "librime-lua", "librime-octagram", "librime-predict", "boost")
    if args.download_only:
        for name in needed:
            download(lock["sources"][name], cache)
        print("All locked sources downloaded and verified.", flush=True)
        return
    prepared = {
        name: prepare_source(name, lock["sources"][name], sources, cache)
        for name in needed
    }

    # Build host OpenCC dictionaries (.ocd2 + .json) for Simplified/Traditional conversion
    host_opencc_src = prepare_source("opencc-host", lock["sources"]["opencc"], sources, cache, patches=False)
    host_patch = next(p for p in lock["sources"]["opencc"]["patches"] if p["file"] == "opencc-host.patch")
    host_patch_stamp = host_opencc_src / ".host-patched"
    if not host_patch_stamp.exists():
        apply_locked_patch(host_opencc_src, HERE / "patches" / host_patch["file"], host_patch["sha256"])
        host_patch_stamp.write_text("ok")

    host_marisa_prefix = work / "product/macos/marisa"
    if not (host_marisa_prefix / ".built").exists():
        cmake_build(
            prepared["marisa"],
            work / "cmake/macos/marisa",
            host_marisa_prefix,
            args.jobs,
            platform_cmake_flags("macos") + ["-DBUILD_TESTING=OFF", "-DENABLE_TOOLS=OFF"],
        )
        (host_marisa_prefix / ".built").write_text("ok")

    opencc_data_out = args.opencc_data_output.resolve()
    if not (opencc_data_out / "s2t.json").exists():
        opencc_host_build = work / "cmake/host/opencc-data"
        opencc_stage = work / "product/host-opencc"
        cmake_build(
            host_opencc_src,
            opencc_host_build,
            opencc_stage,
            args.jobs,
            [
                f"-DCMAKE_PREFIX_PATH={host_marisa_prefix.as_posix()}",
                "-DBUILD_SHARED_LIBS=OFF",
                "-DENABLE_GTEST=OFF",
                "-DBUILD_OPENCC_JIEBA_PLUGIN=OFF",
                "-DBUILD_DOCUMENTATION=OFF",
                "-DBUILD_PYTHON=OFF",
            ],
            targets=["opencc_dict", "Dictionaries"],
            install=False,
        )
        run("cmake", "--install", opencc_host_build, "--component", "data")
        if opencc_data_out.exists():
            shutil.rmtree(opencc_data_out)
        shutil.copytree(opencc_stage / "data", opencc_data_out)
        print(f"Generated OpenCC data in {opencc_data_out}", flush=True)

    if args.opencc_data_only:
        return

    core = prepare_librime(args.librime_src, sources, prepared)

    boost_root = work / "boost"
    prepare_boost_headers(prepared["boost"], boost_root / "include", lock["sources"]["boost"]["sha256"])

    xc_args = []
    for plat in args.platforms:
        lib_path, headers_dir = build_platform(plat, core, prepared, boost_root, work, args.jobs)
        xc_args += ["-library", str(lib_path), "-headers", str(headers_dir)]

    output = args.output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    stage_dir = Path(tempfile.mkdtemp(prefix=".rime-xcfw-", dir=output.parent))
    staged_output = stage_dir / output.name
    backup_output = output.parent / f".{output.name}.bak-{os.getpid()}"
    try:
        run("xcodebuild", "-create-xcframework", *xc_args, "-output", staged_output)
        if backup_output.exists():
            shutil.rmtree(backup_output)
        moved_existing = False
        if output.exists():
            output.rename(backup_output)
            moved_existing = True
        try:
            staged_output.rename(output)
        except Exception:
            if moved_existing and backup_output.exists() and not output.exists():
                backup_output.rename(output)
            raise
        if moved_existing and backup_output.exists():
            shutil.rmtree(backup_output)
    finally:
        if stage_dir.exists():
            shutil.rmtree(stage_dir)
    print(f"Successfully created {output}", flush=True)


if __name__ == "__main__":
    main()
