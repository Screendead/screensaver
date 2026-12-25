import subprocess, sys, re, concurrent.futures as f
def one(p):
    e = subprocess.run(['ffmpeg','-hide_banner','-nostats','-i',p,'-af','ebur128=framelog=info','-f','null','-'],capture_output=True,text=True).stderr
    s = [float(m) for m in re.findall(r'S:\s*(-?[\d.]+|-inf)', e) if m != '-inf']
    m_ = [float(m) for m in re.findall(r'\bM:\s*(-?[\d.]+)', e)]
    i = re.findall(r'I:\s*(-?[\d.]+) LUFS', e)[-1]
    quiet = sum(x < -45 for x in m_) / max(len(m_), 1)
    return p, float(i), max(s or [-99]), sorted(m_)[len(m_)//2] if m_ else -99, quiet
rows = list(f.ThreadPoolExecutor(6).map(one, sys.argv[1:]))
print(f"{'fight':14}{'whole':>8}{'loudest 3 s':>13}{'median':>9}{'near silent':>13}")
for p,i,s,m,q in sorted(rows, key=lambda r: -r[1]): print(f"{p.split('.')[0]:14}{i:8.1f}{s:13.1f}{m:9.1f}{100*q:12.0f}%")
