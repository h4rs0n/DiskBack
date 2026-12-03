#!/usr/bin/env python3
"""Fetch and export the inputs declared in sources.lock."""

import argparse
import fcntl
import hashlib
import json
import re
import subprocess
import tempfile
from pathlib import Path
from urllib.parse import urlparse


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def git(repo, *args, **kwargs):
    return subprocess.run(["git", "--git-dir", str(repo), *args], check=True, **kwargs)


def export_git(cache, exports, name, revision, url, offline):
    repo = cache / f"{name}.git"
    ref = f"refs/diskback/{revision}"
    exists = repo.is_dir() and subprocess.run(
        ["git", "--git-dir", str(repo), "show-ref", "--verify", "--quiet", ref]
    ).returncode == 0
    if not exists:
        if offline:
            raise ValueError(f"offline cache is missing {name} at {revision}")
        if not repo.exists():
            subprocess.run(["git", "init", "--quiet", "--bare", str(repo)], check=True)
        git(repo, "fetch", "--depth=1", "--no-tags", url, revision)
        actual = git(repo, "rev-parse", "FETCH_HEAD^{commit}", stdout=subprocess.PIPE, text=True)
        if actual.stdout.strip() != revision:
            raise ValueError(f"{name}: fetched commit differs from the lock")
        git(repo, "update-ref", ref, revision)
    actual = git(repo, "rev-parse", f"{ref}^{{commit}}", stdout=subprocess.PIPE, text=True)
    if actual.stdout.strip() != revision:
        raise ValueError(f"{name}: cached ref differs from the lock")
    git(repo, "fsck", "--no-dangling", ref)

    output = exports / name
    archive = exports / f"{name}-{revision}.tar"
    if archive.exists() and (output / ".diskback-revision").is_file():
        recorded = (output / ".diskback-revision").read_text().split()
        if recorded == [revision, digest(archive)]:
            return archive
    if output.exists():
        raise ValueError(f"{output} belongs to a different or incomplete source export; use a fresh OUT")
    with tempfile.TemporaryDirectory(dir=exports, prefix=f".{name}-") as temporary:
        temporary = Path(temporary)
        content = temporary / "tree"
        content.mkdir()
        tar = temporary / "source.tar"
        git(repo, "archive", "--format=tar", f"--output={tar}", revision)
        subprocess.run(["tar", "-xf", str(tar), "-C", str(content)], check=True)
        (content / ".diskback-revision").write_text(f"{revision} {digest(tar)}\n")
        tar.replace(archive)
        content.rename(output)
    return archive


def fetch_archive(cache, name, expected, url, offline):
    package = cache / name
    package.mkdir(exist_ok=True)
    filename = Path(urlparse(url).path).name
    path = package / filename
    if not path.exists():
        if offline:
            raise ValueError(f"offline cache is missing {path}")
        with tempfile.TemporaryDirectory(dir=package, prefix=".download-") as temporary:
            download = Path(temporary) / filename
            subprocess.run(["curl", "--fail", "--location", "--silent", "--show-error",
                            "--retry", "2", "--connect-timeout", "15", "--output",
                            str(download), url], check=True)
            if digest(download) != expected:
                raise ValueError(f"downloaded {filename} failed SHA-256 verification")
            download.replace(path)
    if digest(path) != expected:
        raise ValueError(f"cached {path} failed SHA-256 verification")
    return path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lock", type=Path)
    parser.add_argument("cache", type=Path)
    parser.add_argument("exports", type=Path)
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--cached-linux", action="store_true",
                        help="use the locked Linux archive from the cache for toolchain headers")
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    args.exports.mkdir(parents=True, exist_ok=True)
    manifest = {}
    with (args.cache / ".diskback-fetch.lock").open("a") as guard:
        fcntl.flock(guard, fcntl.LOCK_EX)
        for line in args.lock.read_text().splitlines():
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            kind, name, revision, url = line.split()
            if name in manifest or not re.fullmatch(r"[a-z0-9-]+", name):
                raise ValueError(f"invalid or repeated source name: {name}")
            if kind == "git" and re.fullmatch(r"[0-9a-f]{40}", revision):
                path = export_git(args.cache, args.exports, name, revision, url, args.offline)
            elif kind == "archive" and re.fullmatch(r"[0-9a-f]{64}", revision):
                path = fetch_archive(args.cache, name, revision, url,
                                     args.offline or (args.cached_linux and name == "linux"))
            else:
                raise ValueError(f"invalid source lock entry: {line}")
            manifest[name] = {"type": kind, "revision_or_sha256": revision, "url": url,
                              "archive": path.name, "archive_sha256": digest(path)}
        temporary = args.exports / "manifest.json.tmp"
        temporary.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
        temporary.replace(args.exports / "manifest.json")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"diskBack sources: {error}") from error
