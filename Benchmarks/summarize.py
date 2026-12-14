import statistics as st,csv,glob
for fname in sorted(glob.glob("cpu*.csv")):
 with open(fname) as f:q=list(csv.DictReader(f))
 if not q:continue
 a=[r for r in q if r['background']=='0']
 b=[r for r in q if r['background']=='1']
 if not a or not b:continue
 print(fname,len(q))
 for key in ['foreground_work_ms_p50','foreground_work_ms_p95','background_blocks_per_s']:
  x,y=[st.median(float(k[key]) for k in v) for v in (a,b)]
  print(key,round(x,3),round(y,3),round(100*(y/x-1),1))
