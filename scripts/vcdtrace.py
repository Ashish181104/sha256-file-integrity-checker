"""Minimal VCD reader used by scripts/plot_figures.py (value of any signal at any time)."""
import bisect


class VCD:
    def __init__(self, path):
        self.sig = {}      # full name -> id
        self.width = {}    # id -> width
        self.ch = {}       # id -> ([times], [values])
        scope = []
        t = 0
        with open(path) as f:
            hdr = True
            for line in f:
                line = line.strip()
                if not line:
                    continue
                if hdr:
                    if line.startswith("$scope"):
                        scope.append(line.split()[2])
                    elif line.startswith("$upscope"):
                        scope.pop()
                    elif line.startswith("$var"):
                        p = line.split()
                        w, i, name = int(p[2]), p[3], p[4]
                        full = ".".join(scope + [name])
                        self.sig.setdefault(full, i)
                        self.width[i] = w
                        self.ch.setdefault(i, ([], []))
                    elif line.startswith("$enddefinitions"):
                        hdr = False
                    continue
                if line[0] == "#":
                    t = int(line[1:])
                elif line[0] in "01xzXZ":
                    self._add(line[1:], t, line[0])
                elif line[0] in "bB":
                    v, i = line[1:].split()
                    self._add(i, t, v)
                elif line[0] in "rR":
                    pass

    def _add(self, i, t, v):
        if i not in self.ch:
            return
        ts, vs = self.ch[i]
        if ts and ts[-1] == t:
            vs[-1] = v
        else:
            ts.append(t)
            vs.append(v)

    def find(self, suffix):
        m = [k for k in self.sig if k.endswith(suffix)]
        if not m:
            raise KeyError(suffix)
        m.sort(key=len)
        return m[0]

    def at(self, name, t):
        i = self.sig[name] if name in self.sig else self.sig[self.find(name)]
        ts, vs = self.ch[i]
        k = bisect.bisect_right(ts, t) - 1
        if k < 0:
            return None, self.width[i]
        return vs[k], self.width[i]

    def val(self, name, t):
        v, w = self.at(name, t)
        if v is None or any(c in "xXzZ" for c in v):
            return None
        return int(v, 2)

    def edges(self, clk):
        i = self.sig[self.find(clk)]
        ts, vs = self.ch[i]
        return [t for t, v in zip(ts, vs) if v == "1"]
