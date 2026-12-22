"""Encode before-and-after captures, peak reach measurements and review player."""
import json
from pathlib import Path
import subprocess
from html import escape

HERE = Path(__file__).resolve().parent
BUILD = HERE.parents[2]/'build/gear-capture'
OUT = HERE/'playback'
OUT.mkdir(exist_ok=True)
before=json.loads((BUILD/'before/report.json').read_text())
after=json.loads((BUILD/'after-final/report.json').read_text())
left=json.loads((BUILD/'left-final/report.json').read_text())
clips=[]; tables=[]
for record in after['clips']:
    cid=record['character']; motion=record['motion']; label=('자현' if cid=='ja-hyun' else '나비')+' '+{'special_scarf_sweep':'목도리 연타','equipment_yoyo_ground':'지상 요요','equipment_yoyo_air':'공중 요요'}[motion]
    key=cid+'__'+motion
    def encode(folders,filename):
        cmd=['ffmpeg','-v','error','-y']
        for folder in folders: cmd += ['-framerate','60','-i',str(BUILD/folder/key/'%03d.jpg')]
        if len(folders)==2:
            cmd+=['-filter_complex','[0:v]crop=760:420:40:70[a];[1:v]crop=760:420:40:70[b];[a][b]hstack=inputs=2']
        cmd += ['-c:v','libx264','-crf','19','-pix_fmt','yuv420p','-movflags','+faststart',str(OUT/filename)]
        subprocess.run(cmd,check=True)
    encode(['before','after-final'],key+'.mp4')
    encode(['left-final'],key+'-left.mp4')
    for ver,r in [('before',before),('right',after),('small-left',left)]:
        clip=next(c for c in r['clips'] if c['character']==cid and c['motion']==motion)
        peak=next((f for f in clip['frames'] if f['equipment_phase']=='extend' and f['phase_tick']==17),None)
        outbound=[f for f in clip['frames'] if f['equipment_phase']=='extend']
        returning=[f for f in clip['frames'] if f['equipment_phase']=='return']
        first=outbound[0]['length'] if outbound else None
        retmax=max((f['length'] for f in returning),default=None)
        last=returning[-1]['length'] if returning else None
        if ver != 'before' and peak:
            reach=219 if cid=='ja-hyun' else 210
            assert abs(peak['length']-reach)<1 and abs(first-reach/18)<1, (cid,motion,ver,first,peak)
            assert retmax<=reach+0.001 and abs(last)<0.001, (cid,motion,ver,retmax,last)
        tables.append(dict(character=cid,motion=motion,variant=ver,first_outbound=first,return_max=retmax,return_last=last,seen_frames=sorted(clip['seen']),ticks=clip['frame_count'],peak=peak,
            expected_reach=(219 if cid=='ja-hyun' else 210) if peak and ver!='before' else None))
    clips.append(f'<section><h2>{escape(label)}</h2><p>왼쪽 기존 · 오른쪽 후보</p><video controls muted playsinline preload="metadata" src="{key}.mp4"></video><details><summary>작은 표시 · 왼쪽 방향</summary><video controls muted playsinline preload="none" src="{key}-left.mp4"></video></details></section>')
(OUT/'measurements.json').write_text(json.dumps(dict(peak_distance_from_hand=tables,sources=after['sources'],baseline_commit='0b6d15f2',geometry_commit='75d695d6',errors=before['errors']+after['errors']+left['errors']),indent=2)+'\n')
(OUT/'index.html').write_text('''<!doctype html><html lang="ko"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>목도리·요요 모션 비교</title>
<style>body{font:16px/1.6 system-ui,sans-serif;background:#162722;color:#ecf7ef;margin:0 auto;max-width:1200px;padding:20px}h1{font-size:26px}h2{margin:0}section{padding:20px 0;border-top:1px solid #486050}video{max-width:100%;border-radius:8px}button,summary{cursor:pointer}button{padding:8px 16px}p{margin:8px 0}section video{width:100%}details video{width:70%}a{color:#b4efcf}</style>
<h1>목도리와 요요 · 경기 화면 비교</h1><p>같은 입력으로 재생한 경기의 원화·범위 비교. 각 영상 아래에서 반대 방향과 작은 표시를 확인할 수 있습니다.</p><button data-rate="1">정상 속도</button> <button data-rate="0.5">절반 속도</button> <a href="measurements.json">측정 기록</a>'''+''.join(clips)+'''<script>for(const b of document.querySelectorAll('button'))b.onclick=()=>{for(const v of document.querySelectorAll('video'))v.playbackRate=Number(b.dataset.rate)};</script></html>''')
