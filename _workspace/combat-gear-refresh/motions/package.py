"""Pack approved-reference drawings into isolated fixed-cell Godot review candidates."""
import hashlib
import json
from pathlib import Path
from PIL import Image

OUT = Path(__file__).resolve().parent
ROOT = OUT.parents[2]
def path(p): return str(p.relative_to(ROOT))
def digest(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def dump(p, data): p.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")

# Coordinates measured on the downsampled 128px cell, at the casting fingertip.
hand_points = {
    'ja-hyun__equipment_yoyo_ground': [(56,66),(59,65),(56,69),(45,74),(52,71),(63,68),(96,68),(113,62),(114,61),(110,60),(106,64),(96,66),(78,70),(70,69),(57,69),(55,66)],
    'ja-hyun__equipment_yoyo_air': [(63,74),(65,72),(69,68),(48,79),(54,84),(68,73),(112,69),(119,62),(116,60),(112,61),(109,62),(103,62),(94,64),(69,73),(66,73),(65,72)],
    'nabi__equipment_yoyo_ground': [(92,73),(90,73),(84,74),(81,70),(85,72),(94,69),(105,67),(111,64),(112,63),(111,63),(108,64),(105,66),(92,71),(89,70),(85,73),(87,72)],
    'nabi__equipment_yoyo_air': [(70,70),(72,72),(69,69),(68,67),(68,72),(75,72),(92,68),(106,65),(106,66),(105,66),(104,65),(102,68),(94,69),(81,70),(73,69),(68,69)],
}
scarf_hands=[(57,79),(54,78),(80,64),(43,69),(36,66),(54,71),(64,60),(88,57),(96,48),(84,55),(61,69),(62,72),(48,65),(53,68),(60,74),(57,79)]
scarf_tips=[(91,91),(102,88),(101,64),(19,65),(13,70),(33,84),(92,86),(114,58),(118,37),(110,65),(37,80),(30,78),(25,66),(18,76),(101,89),(96,92)]
# Two 3-tick drawings per live strike, with a mid-crossing pose between extremes.
sweep_sequence=[0,1,2,7, 5,4,6,8,11,3,10,7,5,4,6,8,11,3,10,7,5,4,6,8, 7,10,6,14,13,5,1,15]
movesets={cid:f'assets/combat/movesets/two_fighter_{cid.replace("-","_")}_moveset.tres' for cid in ['ja-hyun','nabi']}
rows=[]
for source in sorted((OUT/'sources').glob('*.png')):
    cid, motion=source.stem.split('__')
    special=motion=='special_scarf_sweep'
    sequence=sweep_sequence if special else list(range(16))
    # Single scale per sheet. Ground body origins use the planted feet; air origins use the tucked shoes.
    scale={'ja-hyun__special_scarf_sweep':.78,'ja-hyun__equipment_yoyo_ground':.78,'ja-hyun__equipment_yoyo_air':.74,'nabi__equipment_yoyo_ground':.76,'nabi__equipment_yoyo_air':.75}[source.stem]
    root_x,root_y={'ja-hyun__special_scarf_sweep':(66,122),'ja-hyun__equipment_yoyo_ground':(68,119),'ja-hyun__equipment_yoyo_air':(74,117),'nabi__equipment_yoyo_ground':(69,121),'nabi__equipment_yoyo_air':(69,119)}[source.stem]
    im=Image.open(source).convert('RGBA')
    grid=im.resize((512,512), Image.Resampling.LANCZOS)
    cols=16 if special else 8
    sheet=Image.new('RGBA',(cols*128,256)); anchors=[]
    for index,pose in enumerate(sequence):
        x,y=(pose%4)*128,(pose//4)*128
        # Source pose 8 crosses the nominal cell by five solid pixels. Shift
        # its crop and ALL anchors together: recover the actual original tip.
        dx = 12 if special and pose == 8 else 0
        sheet.paste(grid.crop((x+dx,y,x+dx+128,y+128)),((index%cols)*128,(index//cols)*128))
        anchor={'body_root':[root_x,root_y]}
        if special: anchor.update(scarf_root=[73,63],scarf_hand=scarf_hands[pose],scarf_tips=[scarf_tips[pose],None])
        else: anchor['equipment_hand']=hand_points[source.stem][pose]
        if dx:
            for k in ['scarf_root','scarf_hand','body_root']:
                a,b=anchor[k]; anchor[k]=[a-dx,b]
            a,b=anchor['scarf_tips'][0]; anchor['scarf_tips']=[[a-dx,b],None]
        anchors.append(anchor)
    png=OUT/(source.stem+'.png'); frames=png.with_suffix('.tres'); sheet.save(png)
    times=[1]*32 if special else [2,2,2,4,4,4,3,3,4,4,4,3,3,2,2,2]
    fps=24 if special else 60
    resource=[f'[gd_resource type="SpriteFrames" load_steps={len(sequence)+2} format=3]',f'[ext_resource type="Texture2D" path="res://{path(png)}" id="1"]']
    for i in range(len(sequence)):
        resource.append(f'[sub_resource type="AtlasTexture" id="frame_{i}"]\natlas = ExtResource("1")\nregion = Rect2({i%cols*128}, {i//cols*128}, 128, 128)')
    frame_text=', '.join(f'{{"duration": {d}, "texture": SubResource("frame_{i}")}}' for i,d in enumerate(times))
    resource.append(f'[resource]\nanimations = [{{"frames": [{frame_text}], "loop": false, "name": &"{motion}", "speed": {fps}}}]\n')
    frames.write_text('\n\n'.join(resource))
    refs=[ROOT/f'assets/character/{cid}/reference/v01/{view}.png' for view in ['combat','side']]
    row=dict(asset_id=f'{cid}-{motion}-gear-r01', type='animation-candidate',character_id=cid,visual_state_id=motion,
             source_path=path(source),source_sha256=digest(source),path=path(png),sha256=digest(png),
             sprite_frames_path='res://'+path(frames),frame_count=len(sequence),atlas_columns=cols,cell_size=128,frame_durations=times,
             frame_anchors=anchors,foot_pivot_y=root_y,presentation_scale=scale,fps=fps,loop=False,
             rights='project-original',reference_version='v01',reference_set=f'assets/character/{cid}/reference/v01/reference.json',
             reference_attachments=[dict(path=path(r),sha256=digest(r)) for r in refs],
             creation=dict(provider='OpenAI image_gen',prompt_record=path(OUT/'generation-prompts.json')),
             conversion=dict(source_grid=[4,4],source_size=list(im.size),target_cell=128,source_pose_order=sequence),
             expected_action='발을 딛고 팔·손목이 좌우로 빠르게 왕복하며 천 끝이 뒤따른다.' if special else '손목을 당겼다가 손을 펴서 요요를 던지고 돌아오는 원반을 손안에서 받는다.',
             action_source='docs/gameplay/combat.md' if special else 'docs/gameplay/pebble-yoyo.md')
    if special: row['phase_frame_ranges']=[[0,4],[4,24],[24,32]]
    else: row.update(equipment_resource_path='assets/loadouts/pebble_yoyo_accessory.tres',equipment_phase_frame_ranges=[[0,3],[3,8],[8,13],[13,16]])
    if not special:
        for field, pose in [('candidate_release_hand_from_feet',3),('candidate_cast_hand_from_feet',7)]:
            grip = hand_points[source.stem][pose]
            row[field] = [round((grip[0]-root_x)*scale,3),round((grip[1]-root_y)*scale,3)]
    rows.append(row)
catalog=OUT/'catalog.json'; dump(catalog,dict(schema_version=1,kind='motion-candidates',approval_status='pending',assets=rows,attack_sources=list(movesets.values()),character_movesets=movesets))
dump(OUT/'scope.json',dict(schema_version=1,kind='candidate-motion-review',catalog_sha256=digest(catalog),motions=[dict(character_id=r['character_id'],motion=r['visual_state_id']) for r in rows]))
