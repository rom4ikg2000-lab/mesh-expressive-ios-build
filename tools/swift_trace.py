import sys

BACKSLASH = chr(92)


def trace(path):
    text = open(path, encoding="utf-8").read()
    pairs = {'}': '{', ')': '(', ']': '['}
    opens = set('{([')
    stack = []
    i = 0
    n = len(text)
    line = 1
    while i < n:
        ch = text[i]
        if ch == '\n':
            line += 1
            i += 1
            continue
        if ch == '"':
            j = i + 1
            while j < n:
                if text[j] == BACKSLASH:
                    j += 2
                    continue
                if text[j] == '"':
                    break
                j += 1
            i = j + 1
            continue
        if ch == '/' and i + 1 < n and text[i + 1] == '/':
            while i < n and text[i] != '\n':
                i += 1
            continue
        if ch in opens:
            stack.append((ch, line))
        elif ch in pairs:
            if not stack:
                print("EXTRA", ch, "line", line)
                return
            op, ln = stack.pop()
            if op != pairs[ch]:
                print("MISMATCH opened", op, "line", ln, "closed by", ch, "line", line)
                return
        i += 1
    print("unclosed:", stack)


if __name__ == "__main__":
    trace(sys.argv[1])
