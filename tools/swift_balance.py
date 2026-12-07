"""Quick structural sanity check for Swift sources.

Catches unbalanced braces/parens/brackets before pushing to CI, so a missing
brace does not burn a 20-minute macOS job. Ignores string literals and
comments (including nested block comments).
"""
import glob
import sys


def balance(text):
    stack = []
    i = 0
    n = len(text)
    pairs = {'}': '{', ')': '(', ']': '['}
    opens = set('{([')
    while i < n:
        ch = text[i]
        if ch == '"' and text.startswith('"""', i):
            j = i + 3
            while j < n and not text.startswith('"""', j):
                j += 1
            i = j + 3
            continue
        if ch == '"' or (ch == '#' and text.startswith('#"', i)):
            hashes = 0
            while i + hashes < n and text[i + hashes] == '#':
                hashes += 1
            terminator = '"' + '#' * hashes
            j = i + hashes + 1
            multiline = text.startswith('"""', j)
            while j < n:
                if text.startswith(terminator, j) and (not multiline or text.startswith('"""' + '#' * hashes, j)):
                    j += len(terminator) + (2 if multiline else 0)
                    break
                if text[j] == '\\' and hashes == 0:
                    j += 2
                    continue
                j += 1
            i = j
            continue
        if ch == '/' and i + 1 < n and text[i + 1] == '/':
            while i < n and text[i] != '\n':
                i += 1
            continue
        if ch == '/' and i + 1 < n and text[i + 1] == '*':
            depth = 1
            i += 2
            while i < n and depth:
                if text.startswith('/*', i):
                    depth += 1
                    i += 2
                    continue
                if text.startswith('*/', i):
                    depth -= 1
                    i += 2
                    continue
                i += 1
            continue
        if ch in opens:
            stack.append((ch, text.count('\n', 0, i) + 1))
        elif ch in pairs:
            line = text.count('\n', 0, i) + 1
            if not stack:
                return [("extra closing %r" % ch, line)]
            op, ln = stack.pop()
            if op != pairs[ch]:
                return [("%r closed by %r (opened line %d)" % (op, ch, ln), line)]
        i += 1
    if stack:
        return [("unclosed %r opened line %d" % (op, ln), 0) for op, ln in stack]
    return []


def main():
    files = sorted(
        glob.glob("MeshExpressive/**/*.swift", recursive=True)
        + glob.glob("MeshExpressiveTests/**/*.swift", recursive=True)
        + glob.glob("MeshExpressiveWidgets/**/*.swift", recursive=True)
    )
    bad = 0
    for path in files:
        with open(path, encoding='utf-8') as handle:
            errors = balance(handle.read())
        if errors:
            bad += 1
            print(path)
            for message, line in errors[:5]:
                print("   ", message, "line", line)
    print("checked %d files, %d with issues" % (len(files), bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
