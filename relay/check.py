"""Check the authenticated relay. Optional PCM path sends one API request."""
import json, urllib.request, urllib.error, ssl, base64, sys
from pathlib import Path
base=Path.home()/'.config/homie-g2'
host=(base/'ip').read_text().strip()
token=(base/'token').read_text().strip()
path='/health'
body=None
if len(sys.argv)>1:
    path='/ask'
    body=json.dumps(dict(audio=base64.b64encode(Path(sys.argv[1]).read_bytes()).decode(),history=[])).encode()
req=urllib.request.Request('https://'+host+':8743'+path,data=body, headers={'Authorization':'Bearer '+token,'Content-Type':'application/json'})
try:
    with urllib.request.urlopen(req,context=ssl.create_default_context(cafile=str(base/'server.pem')),timeout=30) as res:
        print(res.read().decode())
except urllib.error.HTTPError as e:
    print(e.code,e.read().decode())
    sys.exit(1)
