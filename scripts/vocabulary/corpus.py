#!/usr/bin/env python3
"""Checks a vocabulary corpus and writes the audio it is missing.

A corpus is a folder with corpus.json and audio/<clip id>.flac. A clip whose voice is a macOS
voice is synthesized with `say`. A clip whose voice is "recorded" is converted from
recordings/<clip id>.<any audio type>. Both need ffmpeg. audio.json keeps what each file says, so
audio whose voice or sentence changed is written again.
"""

import argparse
import json
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

DEFAULT = Path(__file__).resolve().parent / "corpus"
RECORDED = "recorded"
ENCODE = "-ar 16000 -ac 1 -c:a flac -sample_fmt s16 -map_metadata -1 -fflags +bitexact -flags:a +bitexact".split()


def contains(text, form):
    return re.search(rf"(?<!\w){re.escape(form)}(?!\w)", text) is not None


def load(folder):
    """The corpus. Refuses a private one inside a git checkout, where a commit could publish it."""
    corpus = json.loads((folder / "corpus.json").read_text(encoding="utf-8"))
    if not corpus["synthetic"] and any((parent / ".git").exists() for parent in [*folder.resolve().parents, folder]):
        sys.exit(f"{folder} holds private recordings inside a git checkout. Move it out of the repository.")
    return corpus


def says(clip):
    return f"{clip['voice']}: {clip.get('spoken', clip['text'])}"


def words(text):
    """The words the app's own word error rate compares: no case, no punctuation."""
    bare = ("".join(filter(str.isalnum, word)) for word in text.lower().split())
    return [word for word in bare if word]


def position(text, form):
    """Where the words of `form` start among the words of `text`, or None."""
    whole, wanted = words(text), words(form)
    return next((at for at in range(len(whole)) if whole[at:at + len(wanted)] == wanted), None)


def problems(corpus):
    """What makes a corpus unscorable: one line per fault."""
    found = []
    vocabulary = corpus["vocabulary"]
    seen = set()
    for clip in corpus["clips"]:
        name = clip["id"]
        if not re.fullmatch(r"[a-z0-9-]+", name):
            found.append(f"{name}: an id is lowercase letters, digits and dashes")
        if name in seen:
            found.append(f"{name}: duplicate id")
        seen.add(name)
        terms, distractors = clip.get("terms", {}), clip.get("distractors", {})
        if not terms and not distractors:
            found.append(f"{name}: needs terms or distractors")
        for term in [*terms, *distractors, *clip.get("accept", {})]:
            if term not in vocabulary:
                found.append(f"{name}: {term} is not in the vocabulary")
        for form in [*terms.values(), *distractors.values()]:
            if not contains(clip["text"], form) or position(clip["text"], form) is None:
                found.append(f"{name}: the text has no {form!r}")
        for term in vocabulary:
            if term not in terms and contains(clip["text"], term):
                found.append(f"{name}: the text has {term!r}, which its terms don't list")
        if corpus["synthetic"] and clip["voice"] == RECORDED:
            found.append(f"{name}: a synthetic corpus holds no recordings; keep them in a private corpus")
    return found


def write_audio(folder, clip):
    out = folder / "audio" / f"{clip['id']}.flac"
    out.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory() as work:
        if clip["voice"] == RECORDED:
            source = next(iter(sorted((folder / "recordings").glob(f"{clip['id']}.*"))), None)
            if source is None:
                sys.exit(f"{clip['id']}: no recordings/{clip['id']}.* in {folder}")
        else:
            source = Path(work) / "speech.aiff"
            subprocess.run(
                ["say", "-v", clip["voice"], "-o", source, clip.get("spoken", clip["text"])], check=True)
        subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-y", "-i", source, *ENCODE, out], check=True)
    print(out.name)


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--corpus", type=Path, default=DEFAULT, help="corpus folder (default: the shared one)")
    parser.add_argument("--check", action="store_true", help="only check; fail when audio is missing")
    args = parser.parse_args()

    corpus = load(args.corpus)
    found = problems(corpus)
    ids = {clip["id"] for clip in corpus["clips"]}
    if corpus["synthetic"] and (args.corpus / "recordings").exists():
        found.append("recordings/: a synthetic corpus holds no recordings; keep them in a private corpus")
    said_path = args.corpus / "audio.json"
    said = json.loads(said_path.read_text(encoding="utf-8")) if said_path.exists() else {}
    missing = [
        clip for clip in corpus["clips"]
        if said.get(clip["id"]) != says(clip) or not (args.corpus / "audio" / f"{clip['id']}.flac").exists()
    ]
    if args.check:
        found += [f"{clip['id']}: no audio of this sentence; run scripts/vocabulary/corpus.py" for clip in missing]
        found += [
            f"{file.name}: audio of no clip; delete it"
            for file in sorted((args.corpus / "audio").glob("*")) if file.stem not in ids
        ]
    if found:
        sys.exit("\n".join(found))
    if not args.check:
        with ThreadPoolExecutor(4) as pool:
            list(pool.map(lambda clip: write_audio(args.corpus, clip), missing))
        said = {clip["id"]: says(clip) for clip in corpus["clips"]}
        said_path.write_text(
            json.dumps(said, ensure_ascii=False, indent=1, sort_keys=True) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
