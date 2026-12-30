"""Looks for secrets, private paths and unwanted words in every commit this branch and the published ones hold.
Ends with the number of findings."""
import os
import re
import subprocess
import sys

SECRETS = re.compile(
    rb"gh[pousr]_[A-Za-z0-9]{20}|github_pat_\w{20}|\bsk-[A-Za-z0-9_-]{20}|\bAKIA[0-9A-Z]{16}\b|\bxox[abprs]-\w{10}|\blin_(?:api|oauth)_\w{20}"
    rb"|\bAIza[\w-]{30}|\beyJ[\w-]{20,}\.eyJ|-----BEGIN [A-Z ]*PRIVATE KEY"
    rb"|(?i:token|secret|passw(?:or)?d|api_?key)[\"']?\s*[:=]\s*[\"'][A-Za-z0-9+/_-]{24,}[\"']")
# Names in samples and tests.
PATHS = re.compile(rb"/(?:Users|home)/(?!sample\b|sam\b|a\b|somebody\b|Library\b|Shared\b|runner\b)[A-Za-z0-9._-]+|/var/folders/\w\w/")
PRIVATE_FILES = re.compile(r"(^|/)(\.env[^/]*|id_[a-z0-9]+|[^/]+\.(pem|p12|key|cer|mobileprovision|keychain-db|sqlite)|\.DS_Store|xcuserdata)(/|$)")
CREDITS = re.compile(rb"(?i)co-authored-by|generated (?:with|by)|written (?:with|by) an? |assisted[- ]by")
words = os.environ.get("WORDS")
WORDS = re.compile(rb"(?i)\b(?:" + words.encode() + rb")\b") if words else None
ITSELF = "scripts/release-history.py"


def git(*arguments, data=None):
    return subprocess.run(["git", *arguments], input=data, capture_output=True, check=True).stdout


findings = 0


def report(what, found):
    global findings
    findings += bool(found)
    print(("FAIL  " if found else "ok    ") + what)
    for line in list(dict.fromkeys(found))[:12]:
        print("      " + line)


refs = ["HEAD", "--remotes", "--tags"]
commits = [c.split(b"\0") for c in git("log", "--format=%h%x00%an <%ae>%x00%cn <%ce>%x00%B%x01", *refs).split(b"\x01") if c.strip()]
paths = {}
for line in git("rev-list", "--objects", *refs).decode().splitlines():
    name, _, path = line.partition(" ")
    if path:
        paths[name] = path
stream = git("cat-file", "--batch", data="\n".join(paths).encode())
now = {line.split()[2] for line in git("ls-tree", "-r", "HEAD").decode().splitlines()}

secrets, private, credits, named, position = [], [], [], [], 0
for name, path in paths.items():
    end = stream.index(b"\n", position)
    _, kind, size = stream[position:end].split()
    content = stream[end + 1:end + 1 + int(size)]
    position = end + 2 + int(size)
    if kind != b"blob" or path == ITSELF:
        continue
    where = path + ("" if name in now else f" (in the history, {name[:8]})")
    if PRIVATE_FILES.search(path):
        private.append(where)
    for pattern, into in ((SECRETS, secrets), (PATHS, private), (CREDITS, credits), (WORDS, named)):
        if pattern:
            # A secret is not repeated in a log.
            into += [where if pattern is SECRETS else f"{where}: {m.group().decode(errors='replace')}" for m in pattern.finditer(content)]
for short, author, committer, message in commits:
    text = author + b"\n" + committer + b"\n" + message
    for pattern, into in ((SECRETS, secrets), (PATHS, private), (CREDITS, credits), (WORDS, named)):
        if pattern:
            into += [f"commit {short.decode().strip()}: {m.group().decode(errors='replace')}" for m in pattern.finditer(text)]

print(f"note  {len(commits)} commits and {len(paths)} files and folders, by {', '.join(sorted({c[i].decode() for c in commits for i in (1, 2)}))}")
report("no secrets", secrets)
report("no private paths or files", private)
report("no credits to a tool in messages and files", credits)
if WORDS:
    report("none of the words you gave", named)
sys.exit(findings)
