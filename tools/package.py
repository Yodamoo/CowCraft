"""Build the exact runtime package and its SHA256/TOC/version manifest."""
import hashlib,json,re,sys,zipfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def validate():
    paths=list((ROOT/'CowCraft').iterdir())
    assert all(p.is_file() and not p.is_symlink() and (p.name.endswith('.lua') or p.name in ('CowCraft.toc','README.md')) for p in paths),'Unexpected runtime/private file or directory'
    assert len({p.name.lower() for p in paths})==len(paths),'Runtime name collision'
    files={p.name:p.read_bytes() for p in paths}
    toc=files['CowCraft.toc'].decode('utf-8');version=re.search(r'^## Version: (\d+\.\d+\.\d+)\r?$',toc,re.M).group(1)
    assert re.search(r'^ns.VERSION = "([^"]+)"',files['Version.lua'].decode(),re.M).group(1)==version
    assert f'## {version}' in (ROOT/'CHANGELOG.md').read_text(encoding='utf-8').splitlines()
    load=[line.strip() for line in toc.splitlines() if line.strip().endswith('.lua')]
    assert len(load)==len(set(load)) and all(n in files for n in load)
    assert set(load)=={n for n in files if n.endswith('.lua')},'Runtime Lua omitted from TOC'
    manifest={'schema':1,'version':version,'load_list':load,'files':{n:hashlib.sha256(b).hexdigest() for n,b in sorted(files.items())}}
    return files,manifest
def build(path):
    files,m=validate();files['manifest.json']=(json.dumps(m,indent=2,sort_keys=True)+'\n').encode()
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    with zipfile.ZipFile(path,'w',compression=zipfile.ZIP_DEFLATED) as z:
        for n,b in sorted(files.items()): z.writestr('CowCraft/'+n,b)
    print(f'Validated {m["version"]}: {len(files)} package files, {len(m["load_list"])} Lua modules')
if __name__=='__main__':
    if len(sys.argv)>1:build(sys.argv[1])
    else:
        f,m=validate();print(f'Validated {m["version"]}: {len(f)} source runtime files')
