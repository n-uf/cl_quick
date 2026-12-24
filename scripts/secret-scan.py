#!/usr/bin/env python3
"""Looks for what must never be in this public repository: secrets, by the shape of their text, and words from a private list.

  scripts/secret-scan.py                    every file git tracks here (and new ones not ignored), for secrets
  scripts/secret-scan.py --terms LIST       and for the words LIST names, as salted hashes (or SECRET_SCAN_TERMS=LIST)
  scripts/secret-scan.py --make-list WORD…  prints such a list, with a new salt (a phrase is one argument: "two words"; aCamelCase
                                            name counts both ways, as its words and as one word)
  scripts/secret-scan.py --selftest         proves both, on made-up text

A find is told as file, line and kind, never the text itself: a log is public too. The status is 1 when something was found.

A list is lines of hex: `salt <hex>`, then one HMAC-SHA256 of a word (small letters, only a-z and 0-9; a phrase's words joined by
one blank) under that salt. No list is committed here, on purpose: whoever has the salt and the hashes can try every
word there is, and a short name is found at once. So a list is as private as its words, and whoever has one passes its path.
Without one the run says that no words were looked for. Python's own library only; macOS and Linux.
"""
import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import subprocess
import sys

KINDS = [
    ("a private key", r"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----"),
    ("an Anthropic key or token", r"\bsk-ant-[a-z0-9]+-[A-Za-z0-9_-]{20,}"),
    ("an OpenAI key", r"\bsk-(?:proj|svcacct|admin)-[A-Za-z0-9_-]{20,}"),
    ("a GitHub token", r"\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{40,})"),
    ("an npm token", r"\bnpm_[A-Za-z0-9]{36}\b"),
    ("an AWS key", r"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"),
    ("a Google key", r"\bAIza[0-9A-Za-z_-]{35}\b"),
    ("a Slack token", r"\bxox[abeoprs]-[A-Za-z0-9-]{20,}"),
    ("a Stripe key", r"\b[rs]k_live_[0-9A-Za-z]{20,}"),
    ("a signed web token", r"\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"),
]
KINDS = [(name, re.compile(pattern)) for name, pattern in KINDS]
# the checks' own made-up ones say what they are, or run along the alphabet or the digits
MADE_UP = re.compile(r"SAMPLE|EXAMPLE|notareal|abcdefgh|1234567890", re.IGNORECASE)
LONGEST_PHRASE = 3


def secrets_in(line):
    return [name for name, pattern in KINDS for m in pattern.finditer(line)
            # (a key's first line names nothing by itself: made up when what follows it on the line is)
            if not MADE_UP.search(m.group(0) if name != "a private key" else line[m.start():]) and not is_fixture_pem(name, line, m)
            and not is_unsigned(name, m.group(0))]


def is_unsigned(name, token):
    """A web token whose own head says that nobody signed it ({"alg": "none"}): it opens nothing, so it is a check's sample."""
    if name != "a signed web token":
        return False
    head = token.split(".")[0]
    try:
        head = json.loads(base64.urlsafe_b64decode(head + "=" * (-len(head) % 4)))
    except ValueError:
        return False
    return isinstance(head, dict) and head.get("alg") == "none"


def is_fixture_pem(name, line, m):
    """A whole key written on one line of a check, too short to be one."""
    return name == "a private key" and "-----END" in line[m.end():] and len(line[m.end():].split("-----END")[0]) < 200


def digest(salt, words):
    return hmac.new(salt, " ".join(words).encode(), hashlib.sha256).hexdigest()


def words_of(text):
    """The words of a text as a list has them; aCamelCase and snake_case are words too."""
    text = re.sub(r"([a-z0-9])([A-Z])", r"\1 \2", text)
    return re.findall(r"[a-z0-9]+", text.lower())


def read_list(path):
    salt, hashes = None, set()
    with open(path, encoding="ascii") as f:
        for n, line in enumerate(f, 1):
            line = line.split("#")[0].strip()
            if not line:
                continue
            if m := re.fullmatch(r"salt ([0-9a-f]{32,})", line):
                salt = bytes.fromhex(m.group(1))
            elif re.fullmatch(r"[0-9a-f]{64}", line):
                hashes.add(line)
            else:
                sys.exit(f"secret scan: line {n} of the word list is neither a salt nor a hash")
    if salt is None or not hashes:
        sys.exit("secret scan: the word list has no salt or no hash")
    return salt, hashes


def listed_in(line, terms, seen):
    """Whether a listed word or phrase is in the line; `seen` keeps the answers, for the same words come again and again."""
    salt, hashes = terms
    # both ways: spendRate is "spend rate", and SOMEname is "somename"
    for words in (words_of(line), re.findall(r"[a-z0-9]+", line.lower())):
        for size in range(1, LONGEST_PHRASE + 1):
            for i in range(len(words) - size + 1):
                key = tuple(words[i:i + size])
                if key not in seen:
                    seen[key] = digest(salt, key) in hashes
                if seen[key]:
                    return True
    return False


def scan(files, terms):
    """(file, line, kind) of each find; a file's own name is its line 0."""
    found, read, seen = [], 0, {}
    for path in files:
        if terms and listed_in(path, terms, seen):
            found.append((path, 0, "a word of the private list, in its name"))
        if os.path.islink(path) or not os.path.isfile(path):
            continue
        with open(path, "rb") as f:
            data = f.read()
        if b"\0" in data[:8192]:
            continue
        read += 1
        for n, line in enumerate(data.decode("utf-8", "replace").splitlines(), 1):
            found += [(path, n, kind) for kind in secrets_in(line)]
            if terms and listed_in(line, terms, seen):
                found.append((path, n, "a word of the private list"))
    return found, read


def tracked():
    """What git tracks, and what it would take in with the next `git add` (new files that no ignore rule names)."""
    out = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], check=True, capture_output=True).stdout
    return [os.fsdecode(p) for p in out.split(b"\0") if p]


def hashes_of(salt, words):
    """The hashes a list has for these words; aCamelCase name is there as one word too, for it is also written all small or all large."""
    hashes = set()
    for w in words:
        if parts := words_of(w):
            hashes.add(digest(salt, parts))
            if re.fullmatch(r"[A-Za-z0-9]+", w):
                hashes.add(digest(salt, ["".join(parts)]))
    return hashes


def make_list(words):
    salt = secrets.token_bytes(32)
    print("salt " + salt.hex())
    for h in sorted(hashes_of(salt, words)):
        print(h)


def selftest():
    import tempfile
    # (put together here, so that this file is no find of its own)
    real = ["sk-ant-" + "api03-" + "Zk39xQ" * 5, "ghp_" + "Zk39xQ" * 6, "AKIA" + "ZK39XQWP" * 2, "npm_" + "Zk39xQ" * 6, "AIza" + "Zk39x" * 7,
            "xoxb-" + "93847201938-Zk39xQWpLm", "eyJ" + "hbGciOiJI" * 2 + ".eyJ" + "zdWIiOiIx" * 2 + ".Zk39xQWpLmZk39", "-----BEGIN RSA " + "PRIVATE KEY-----"]
    def token(head):
        return ".".join(base64.urlsafe_b64encode(t.encode()).decode().rstrip("=") for t in (head, '{"sub":"ann","n":1}', "Zk39xQWpLm"))
    real += [token('{"alg":"HS256"}'), token('{"alg":"HS256","typ":"none"}'), token('{"typ":"JWT"}')]
    made_up = ["sk-ant-api03-SAMPLEONLYnotarealkeyDONOTUSE0123abcd", "sk-ant-…4f2a", "a sk-ant- prefix", "ghp_short", token('{"alg":"none"}')]
    bad = [f"missed a secret: number {i}" for i, s in enumerate(real) if not secrets_in(f"let key = \"{s}\"")]
    bad += [f"a made-up one was taken for a secret: {s}" for s in made_up if secrets_in(s)]
    salt = b"0" * 32
    terms = (salt, hashes_of(salt, ["Plum Orchard", "quincegate", "MedlarLane"]))
    for text, want in [("see plum-orchard for it", True), ("plumOrchard()", True), ("PLUM_ORCHARD=1", True), ("QuinceGate", True), ("QUINCEGATE", True),
                       ("MedlarLane", True), ("medlar-lane", True), ("medlarlane.txt", True), ("MEDLARLANE=1", True),
                       ("plum, then an orchard", False), ("quince gate", False), ("medlar", False), ("nothing here", False)]:
        if listed_in(text, terms, {}) != want:
            bad.append(f"the list on '{text}': not {want}")
    with tempfile.TemporaryDirectory() as d:
        name = os.path.join(d, "plum-orchard.txt")
        with open(name, "w", encoding="utf-8") as f:
            f.write("first\n" + real[0] + "\n")
        found, _ = scan([name], terms)
        if [(n, k) for _, n, k in found] != [(0, "a word of the private list, in its name"), (2, "an Anthropic key or token")]:
            bad.append(f"a planted file: {[(n, k) for _, n, k in found]}")
    for b in bad:
        print("FAIL secret scan selftest: " + b)
    print("secret scan selftest: " + (f"{len(bad)} failed" if bad else "passed"))
    return 1 if bad else 0


def main(args):
    if args[:1] == ["--selftest"] and len(args) == 1:
        return selftest()
    if args[:1] == ["--make-list"] and len(args) > 1:
        make_list(args[1:])
        return 0
    path = os.environ.get("SECRET_SCAN_TERMS", "")
    if args[:1] == ["--terms"] and len(args) == 2:
        path = args[1]
    elif args:
        print(__doc__, file=sys.stderr)
        return 64
    terms = read_list(path) if path else None
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    found, read = scan(tracked(), terms)
    for file, n, kind in found:
        print(f"FAIL {file}:{n}: {kind}")
    if read == 0:
        print("FAIL secret scan: no file was read")
        return 1
    about = f"{len(terms[1])} words of a private list" if terms else "no private word list given, none looked for"
    print(f"secret scan: {len(found)} found in {read} files ({about})" if found else f"secret scan: ok, {read} files ({about})")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
