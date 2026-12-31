"""Opt-in live SSDP check. Share only temporary synthetic bytes."""
import json, socket, subprocess, sys, tempfile, time
from pathlib import Path
from urllib.request import Request, build_opener, ProxyHandler
from xml.etree import ElementTree as ET

group = ('239.255.255.250',1900)
device = 'urn:schemas-upnp-org:device:MediaServer:1'
fetch = build_opener(ProxyHandler({})).open

def check():
    with tempfile.TemporaryDirectory() as d, socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as client:
        root = Path(d).resolve()
        file = root/'Nautilus-test.mp4'
        file.write_bytes(bytes(range(256))*100000)
        engine = sys.argv[1] if len(sys.argv)>1 else 'server.py'
        p = subprocess.Popen([sys.executable,engine] if engine.endswith('.py') else [engine],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
        try:
            p.stdin.write(json.dumps(dict(name='Nautilus Test', roots={str(root):'Películas'},files={'Películas':[str(file)]}))+'\n')
            p.stdin.flush()
            print(p.stdout.readline().strip(),flush=True)
            assert p.poll() is None
            client.settimeout(3)
            for target in (device,'ssdp:all','upnp:rootdevice'):
                client.sendto(('M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: '+target+'\r\n\r\n').encode(),group)
                deadline = time.monotonic()+4
                while time.monotonic()<deadline:
                    packet, source = client.recvfrom(8192)
                    if b'Nautilus/' not in packet:
                        continue
                    headers = dict(line.split(': ',1) for line in packet.decode().splitlines() if ': ' in line)
                    url = headers['LOCATION']
                    assert url.startswith('http://'+source[0]+':')
                    if ET.fromstring(fetch(url,timeout=3).read()).findtext('.//{*}friendlyName')=='Nautilus Test':
                        break
                else:
                    raise RuntimeError(target)
                print(target, 'OK')
            description = ET.fromstring(fetch(url,timeout=3).read())
            for icon in description.findall('.//{*}icon'):
                path = icon.findtext('{*}url')
                assert fetch(url.rsplit('/',1)[0]+path,timeout=3).read().startswith(b'\x89PNG')
            action = 'urn:schemas-upnp-org:service:ContentDirectory:1'
            body = f'<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:Browse xmlns:u="{action}"><ObjectID>1</ObjectID><BrowseFlag>BrowseDirectChildren</BrowseFlag><StartingIndex>0</StartingIndex><RequestedCount>10</RequestedCount></u:Browse></s:Body></s:Envelope>'
            req = Request(url.rsplit('/',1)[0]+'/ContentDirectory',body.encode(),{'Content-Type':'text/xml','SOAPACTION':'"'+action+'#Browse"'})
            listing = ET.fromstring(fetch(req,timeout=3).read()).findtext('.//Result')
            video = ET.fromstring(listing).findtext('.//{*}res')
            response = fetch(Request(video,headers={'Range':'bytes=100-999'}),timeout=3)
            assert response.status==206 and response.read()==file.read_bytes()[100:1000]
            with fetch(video,timeout=10) as stream:
                assert stream.read() == file.read_bytes()
            p.stdin.write('{"diagnose":true}\n')
            p.stdin.flush()
            import select
            result = ''
            for _ in range(20):
                if not select.select([p.stdout],[],[],6)[0]:
                    break
                result = p.stdout.readline()
                if result.startswith('diagnostic'):
                    break
            assert 'Catálogo ✓' in result, result
            print('Browse + Range + 25.6 MB + diagnostic OK')
        finally:
            p.terminate()
            p.wait(timeout=5)

if __name__ == '__main__':
    check()
