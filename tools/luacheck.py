import re, sys
def tokens(src):
    i, n, line = 0, len(src), 1
    while i < n:
        c = src[i]
        if c == "\n": line += 1; i += 1; continue
        if c in " \t\r": i += 1; continue
        if src.startswith("--", i):
            m = re.match(r"--\[(=*)\[", src[i:])
            if m:
                close = "]" + m.group(1) + "]"
                j = src.find(close, i)
                if j < 0: yield ("ERR", "unterminated long comment", line); return
                line += src[i:j].count("\n"); i = j + len(close); continue
            j = src.find("\n", i); i = n if j < 0 else j; continue
        if c in "\"'":
            q = c; j = i + 1
            while j < n and src[j] != q:
                if src[j] == "\\": j += 1
                if j < n and src[j] == "\n": yield ("ERR", "newline in string", line); return
                j += 1
            if j >= n: yield ("ERR", "unterminated string", line); return
            yield ("STR", src[i:j+1], line); i = j + 1; continue
        m = re.match(r"\[(=*)\[", src[i:])
        if m:
            close = "]" + m.group(1) + "]"
            j = src.find(close, i)
            if j < 0: yield ("ERR", "unterminated long string", line); return
            yield ("STR", "", line); line += src[i:j].count("\n"); i = j + len(close); continue
        m = re.match(r"[A-Za-z_][A-Za-z_0-9]*", src[i:])
        if m: yield ("ID", m.group(0), line); i += len(m.group(0)); continue
        m = re.match(r"0[xX][0-9a-fA-F]+|\d+\.?\d*([eE][+-]?\d+)?", src[i:])
        if m and m.group(0): yield ("NUM", m.group(0), line); i += len(m.group(0)); continue
        yield ("SYM", c, line); i += 1

def check(path):
    src = open(path, encoding="utf-8").read()
    stack = []; errs = []
    pairs = {")": "(", "]": "[", "}": "{"}
    prev = None
    for kind, val, line in tokens(src):
        if kind == "ERR": errs.append(f"{path}:{line}: {val}"); break
        if kind == "ID":
            if val in ("function", "if", "do", "repeat"): stack.append((val, line))
            elif val == "end":
                if not stack or stack[-1][0] not in ("function", "if", "do"): errs.append(f"{path}:{line}: stray 'end' (stack top {stack[-1] if stack else None})"); 
                else: stack.pop()
            elif val == "until":
                if not stack or stack[-1][0] != "repeat": errs.append(f"{path}:{line}: stray 'until'")
                else: stack.pop()
        elif kind == "SYM":
            if val in "([{": stack.append((val, line))
            elif val in ")]}":
                if not stack or stack[-1][0] != pairs[val]: errs.append(f"{path}:{line}: unbalanced '{val}' (top {stack[-1] if stack else None})"); break
                stack.pop()
    if stack and not errs: errs.append(f"{path}: unclosed {stack[-3:]}")
    return errs
bad = 0
for p in sys.argv[1:]:
    e = check(p)
    print(p, "OK" if not e else e)
    bad += len(e)
sys.exit(1 if bad else 0)
