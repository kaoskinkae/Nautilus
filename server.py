"""Small read-only UPnP AV server for the selected local library."""
import json, os, re, socket, sys, threading, time, uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from xml.sax.saxutils import escape
import xml.etree.ElementTree as ET
import ipaddress
from streaming import transfer

DEVICE = 'urn:schemas-upnp-org:device:MediaServer:1'
CD = 'urn:schemas-upnp-org:service:ContentDirectory:1'
CM = 'urn:schemas-upnp-org:service:ConnectionManager:1'
GROUP = ('239.255.255.250', 1900)
SERVER = 'macOS/26 UPnP/1.0 Nautilus/0.2.0'
MIME = dict(mp4='video/mp4', m4v='video/mp4', mov='video/quicktime',
            avi='video/x-msvideo', mkv='video/x-matroska', webm='video/webm',
            mpg='video/mpeg', mpeg='video/mpeg', ts='video/mp2t', m2ts='video/mp2t')
MIME.update(mp3='audio/mpeg', aac='audio/aac', m4a='audio/mp4',
            wav='audio/wav', flac='audio/flac', ogg='audio/ogg')
PROTOCOLS = ','.join('http-get:*:'+m+':*' for m in sorted(set(MIME.values())))


catalog_lock = threading.Lock()
update_id = 1
identifiers = {}


def catalog(config):
    nodes = {'0': ('-1', 'Nautilus', None)}
    children = {'0': []}
    folders = {}

    def add(parent, title, path=None):
        if not path and (parent, title) in folders:
            return folders[parent, title]
        key = identifiers.setdefault((parent, title, path), str(len(identifiers)+1))
        nodes[key] = parent, title, path
        children[parent].append(key)
        if not path:
            folders[parent, title] = key
            children[key] = []
        return key

    category = add('0', 'Películas')
    for kind in ('Películas', 'Series'):
        for filename in config['files'].get(kind, []):
            file = Path(filename)
            roots = [Path(p) for p, k in config['roots'].items()
                     if k == kind and Path(p) in file.parents]
            if not roots or file.resolve() != file or not file.is_file():
                continue
            parent = category
            for part in file.relative_to(max(roots, key=lambda x: len(x.parts))).parts[:-1]:
                parent = add(parent, part)
            add(parent, file.stem, file)
    return nodes, children


def refresh(config):
    global nodes, children, update_id
    new_nodes, new_children = catalog(config)
    with catalog_lock:
        if nodes != new_nodes or children != new_children:
            nodes, children = new_nodes, new_children
            update_id = (update_id + 1) % (2**32)


def watch_library():
    for line in sys.stdin:
        command = json.loads(line)
        if command.get('diagnose'):
            threading.Thread(target=diagnose, daemon=True).start()
        else:
            refresh(command)


SUBTITLES = {'srt': 'application/x-subrip', 'vtt': 'text/vtt',
             'ass': 'text/x-ssa', 'ssa': 'text/x-ssa'}


def captions(video):
    if not video or not MIME.get(video.suffix[1:].lower(), '').startswith('video/'):
        return {}
    result = {}
    for ext in SUBTITLES:
        path = video.with_suffix('.'+ext)
        if path.is_file() and not path.is_symlink() and path.resolve() == path:
            result[ext] = path
    return result


def metadata(key):
    parent, title, file = nodes[key]
    tag = 'item' if file else 'container'
    attrs = '' if file else f' childCount="{len(children[key])}"'
    cls = 'item.videoItem' if file else 'container.storageFolder'
    res = ''
    if file:
        mime = MIME[file.suffix[1:].lower()]
        if mime.startswith('audio/'):
            cls = 'item.audioItem.musicTrack'
        res = f'<res protocolInfo="http-get:*:{mime}:*" size="{file.stat().st_size}">{base}/video/{key}</res>'
        for ext in captions(file):
            url = f'{base}/subtitles/{key}.{ext}'
            res += f'<res protocolInfo="http-get:*:{SUBTITLES[ext]}:*">{url}</res>'
            res += f'<sec:CaptionInfoEx sec:type="{ext}">{url}</sec:CaptionInfoEx>'
    return (f'<{tag} id="{key}" parentID="{parent}" restricted="1"{attrs}>'
            f'<dc:title>{escape(title)}</dc:title><upnp:class>object.{cls}</upnp:class>{res}</{tag}>')


def browse(args):
    key = args.get('ObjectID', '0')
    ids = [key] if args.get('BrowseFlag') == 'BrowseMetadata' else children[key]
    start = max(0, int(args.get('StartingIndex', 0)))
    count = max(0, int(args.get('RequestedCount', 0))) or len(ids)
    selected = ids[start:start+count]
    xml = ('<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
           'xmlns:sec="http://www.sec.co.kr/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
           + ''.join(map(metadata, selected)) + '</DIDL-Lite>')
    return dict(Result=xml, NumberReturned=len(selected), TotalMatches=len(ids), UpdateID=update_id)


ACTIONS = {
    CD: {'Browse': ('ObjectID BrowseFlag Filter StartingIndex RequestedCount SortCriteria',
                    'Result NumberReturned TotalMatches UpdateID', browse),
         'GetSystemUpdateID': ('', 'Id', lambda _: dict(Id=update_id)),
         'GetSearchCapabilities': ('', 'SearchCaps', lambda _: dict(SearchCaps='')),
         'GetSortCapabilities': ('', 'SortCaps', lambda _: dict(SortCaps=''))},
    CM: {'GetProtocolInfo': ('', 'Source Sink', lambda _: dict(Source=PROTOCOLS, Sink='')),
         'GetCurrentConnectionIDs': ('', 'ConnectionIDs', lambda _: dict(ConnectionIDs='0'))}
}


def scpd(service):
    actions, states = '', {}
    for name, (inputs, outputs, _) in ACTIONS[service].items():
        args = ''
        for direction, fields in [('in', inputs), ('out', outputs)]:
            for field in fields.split():
                dtype = 'ui4' if field in 'StartingIndex RequestedCount NumberReturned TotalMatches UpdateID Id'.split() else 'string'
                states[field] = f'<stateVariable sendEvents="no"><name>{field}</name><dataType>{dtype}</dataType></stateVariable>'
                args += f'<argument><name>{field}</name><direction>{direction}</direction><relatedStateVariable>{field}</relatedStateVariable></argument>'
        actions += f'<action><name>{name}</name><argumentList>{args}</argumentList></action>'
    return ('<scpd xmlns="urn:schemas-upnp-org:service-1-0"><specVersion><major>1</major><minor>0</minor></specVersion>'
            f'<actionList>{actions}</actionList><serviceStateTable>{"".join(states.values())}</serviceStateTable></scpd>')


RESOURCE_DIR = Path(sys.executable).resolve().parents[2] if getattr(sys,'frozen',False) else Path(__file__).parent
ICONS = {f'/shell-{n}.png': RESOURCE_DIR / f'shell-{n}.png' for n in (512,256,120,48)}


def description(name, sizes=(512,256,120,48)):
    icons = ''.join(f'<icon><mimetype>image/png</mimetype><width>{n}</width><height>{n}</height><depth>32</depth><url>/shell-{n}.png</url></icon>' for n in sizes if ICONS[f'/shell-{n}.png'].is_file())
    icon_list = '<iconList>'+icons+'</iconList>' if icons else ''
    services = ''
    for service in ACTIONS:
        label = service.split(':')[-2]
        services += (f'<service><serviceType>{service}</serviceType><serviceId>urn:upnp-org:serviceId:{label}</serviceId>'
                     f'<SCPDURL>/{label}.xml</SCPDURL><controlURL>/{label}</controlURL><eventSubURL>/{label}/event</eventSubURL></service>')
    return ('<root xmlns="urn:schemas-upnp-org:device-1-0" xmlns:dlna="urn:schemas-dlna-org:device-1-0">'
            '<specVersion><major>1</major><minor>0</minor></specVersion>'
            f'<device><deviceType>{DEVICE}</deviceType><friendlyName>{escape(name)}</friendlyName>'
            f'<manufacturer>kaoskinkae</manufacturer><modelName>Nautilus</modelName><UDN>{uid}</UDN>'
            f'<dlna:X_DLNADOC>DMS-1.50</dlna:X_DLNADOC>{icon_list}<serviceList>{services}</serviceList></device></root>')


class Handler(BaseHTTPRequestHandler):
    server_version = SERVER

    def xml(self, body):
        data = ('<?xml version="1.0" encoding="utf-8"?>'+body).encode()
        self.send_response(200)
        self.send_header('Vary', 'User-Agent')
        self.send_header('Content-Type', 'text/xml; charset=utf-8')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(data)

    def activity(self, event):
        if __name__ == '__main__':
            if self.client_address[0] == ip:
                return
            agent = self.headers.get('User-Agent', 'DLNA')
            agent = ''.join(c for c in agent if c.isprintable())[:72]
            print(event, self.client_address[0], agent, sep='\t', flush=True)

    def do_POST(self):
        try:
            length = int(self.headers.get('Content-Length', 0))
            if not 0 < length <= 65536:
                raise ValueError()
            data = self.rfile.read(length)
            if b'<!' in data or b'\0' in data:
                raise ValueError()
            action = ET.fromstring(data).find('{*}Body')[0]
            service, method = action.tag[1:].split('}')
            if self.path != '/' + service.split(':')[-2]:
                raise ValueError()
            with catalog_lock:
                values = ACTIONS[service][method][2]({x.tag.split('}')[-1]: x.text or '' for x in action})
            fields = ''.join(f'<{k}>{escape(str(v))}</{k}>' for k, v in values.items())
            self.activity('visit')
            self.xml('<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
                     f'<s:Body><u:{method}Response xmlns:u="{service}">{fields}</u:{method}Response></s:Body></s:Envelope>')
        except (ValueError, KeyError, TypeError, IndexError, ET.ParseError, OSError):
            self.send_error(400)

    def do_GET(self):
        if self.path in ICONS and ICONS[self.path].is_file():
            data = ICONS[self.path].read_bytes()
            self.send_response(200)
            self.send_header('Content-Type','image/png')
            self.send_header('Content-Length',str(len(data)))
            self.end_headers()
            if self.command != 'HEAD':
                self.wfile.write(data)
            return
        if self.path in docs:
            self.activity('visit')
            if self.path == '/device.xml' and '8player' in self.headers.get('User-Agent','').lower() and ICONS['/shell-512.png'].is_file():
                return self.xml(description(config['name'], (512,)))
            return self.xml(docs[self.path])
        match = re.fullmatch(r'/video/([0-9]+)', self.path)
        sub = re.fullmatch(r'/subtitles/([0-9]+)[.](srt|vtt|ass|ssa)', self.path)
        file = match and nodes.get(match[1], (None, None, None))[2]
        if sub:
            video = nodes.get(sub[1], (None, None, None))[2]
            file = captions(video).get(sub[2])
        if not file or file.resolve() != file or not file.is_file():
            return self.send_error(404)
        with file.open('rb') as stream:
            size = os.fstat(stream.fileno()).st_size
            start, end = 0, size-1
            header = self.headers.get('Range')
            if header:
                bounds = re.fullmatch(r'bytes=(\d{0,19})-(\d{0,19})', header)
                if not bounds or not any(bounds.groups()):
                    return self.send_error(416)
                start = int(bounds[1]) if bounds[1] else max(0, size-int(bounds[2]))
                if bounds[1] and bounds[2]:
                    end = min(end, int(bounds[2]))
                if start > end:
                    return self.send_error(416)
            self.send_response(206 if header else 200)
            if header:
                self.send_header('Content-Range', f'bytes {start}-{end}/{size}')
            self.send_header('Content-Type', SUBTITLES[sub[2]] if sub else MIME[file.suffix[1:].lower()])
            if match and self.headers.get('getCaptionInfo.sec'):
                ext = next(iter(captions(file)), None)
                if ext:
                    self.send_header('CaptionInfo.sec', f'{base}/subtitles/{match[1]}.{ext}')
            if self.headers.get('getcontentFeatures.dlna.org') == '1':
                self.send_header('contentFeatures.dlna.org','DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000')
            self.send_header('Accept-Ranges', 'bytes')
            self.send_header('transferMode.dlna.org', 'Streaming')
            remaining = end-start+1
            self.send_header('Content-Length', str(remaining))
            self.end_headers()
            if self.command == 'HEAD':
                return
            self.activity('start')
            try:
                stream.seek(start)
                def report(level):
                    if __name__ == '__main__':
                        print('buffer', self.client_address[0], level, sep='\t', flush=True)
                transfer(stream, remaining, self.wfile.write, report)
            except (BrokenPipeError, ConnectionResetError, TimeoutError):
                pass
            finally:
                self.activity('end')

    do_HEAD = do_GET


class LocalServer(ThreadingHTTPServer):
    def verify_request(self, request, address):
        request.settimeout(30)
        return ipaddress.ip_address(address[0]) in network


def diagnose():
    from http.client import HTTPConnection
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client:
            client.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(ip))
            client.settimeout(3)
            client.sendto(('M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: '+DEVICE+'\r\n\r\n').encode(), GROUP)
            deadline = time.monotonic()+3
            while time.monotonic() < deadline:
                if (base+'/device.xml').encode() in client.recvfrom(8192)[0]:
                    break
            else:
                raise TimeoutError()
        conn = HTTPConnection(ip,http.server_port,timeout=3)
        conn.request('GET','/device.xml')
        root = ET.fromstring(conn.getresponse().read())
        if root.findtext('.//{*}UDN') != uid:
            raise ValueError()
        conn.request('POST','/ContentDirectory',f'<Envelope><Body><u:Browse xmlns:u="{CD}"><ObjectID>0</ObjectID></u:Browse></Body></Envelope>')
        ET.fromstring(ET.fromstring(conn.getresponse().read()).findtext('.//Result'))
        conn.close()
        result = f'SSDP ✓  HTTP ✓  Catálogo ✓  ·  {ip}:{http.server_port}'
    except Exception as error:
        result = 'Error de red local · '+type(error).__name__
    print('diagnostic',ip,result,sep='\t',flush=True)


def discover(ip):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    for option in (socket.SO_REUSEADDR, socket.SO_REUSEPORT):
        sock.setsockopt(socket.SOL_SOCKET, option, 1)
    sock.bind(('', 1900))
    interface = socket.inet_aton(ip)
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, socket.inet_aton(GROUP[0])+interface)
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, interface)
    sock.settimeout(2)
    next_notice = 0
    intervals = iter((1, 3, 10))
    parent = os.getppid()
    while parent == os.getppid() and parent != 1:
        notify = time.monotonic() >= next_notice
        if notify:
            next_notice = time.monotonic()+next(intervals, 45)
            target, address = 'ssdp:all', GROUP
            prefix = 'NOTIFY * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nNTS: ssdp:alive\r\nNT'
        else:
            try:
                packet, address = sock.recvfrom(4096)
            except socket.timeout:
                continue
            if not packet.startswith(b'M-SEARCH ') or ipaddress.ip_address(address[0]) not in network:
                continue
            match = re.search(rb'(?im)^ST:[ \t]*([^\r\n]+)', packet)
            if not match:
                continue
            target = match[1].decode('ascii','ignore').strip()
            prefix = 'HTTP/1.1 200 OK\r\nEXT:\r\nST'
        for kind in ('upnp:rootdevice', uid, DEVICE, CD, CM):
            if target.lower() not in ('ssdp:all', kind.lower()):
                continue
            usn = uid if kind == uid else uid+'::'+kind
            sock.sendto((f'{prefix}: {kind}\r\nUSN: {usn}\r\nLOCATION: {base}/device.xml\r\n'
                         f'SERVER: {SERVER}\r\nCACHE-CONTROL: max-age=180\r\n\r\n').encode(), address)
        if notify:
            print('Servidor activo · '+ip, flush=True)


def device_details(host, location):
    from urllib.parse import urlsplit
    from http.client import HTTPConnection, HTTPException
    try:
        url = urlsplit(location)
        if url.scheme != 'http' or url.hostname != host or url.username is not None:
            return {}
        conn = HTTPConnection(host, url.port or 80, timeout=1)
        try:
            conn.request('GET', (url.path or '/') + ('?' + url.query if url.query else ''))
            res = conn.getresponse()
            if res.status != 200:
                return {}
            raw = res.read(131073)
            if len(raw) > 131072 or b'<!' in raw or b'\x00' in raw:
                return {}
            device = ET.fromstring(raw).find('{*}device')
            if device is None:
                return {}
            return {k: ' '.join((device.findtext('{*}'+k) or '').split())[:80]
                    for k in ('friendlyName', 'manufacturer', 'modelName', 'modelDescription')}
        finally:
            conn.close()
    except (OSError, ValueError, HTTPException, ET.ParseError):
        return {}


def find_media(ip, network):
    from concurrent.futures import ThreadPoolExecutor
    found = {}
    renderer = DEVICE.replace('MediaServer', 'MediaRenderer')
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind((ip, 0))
        sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(ip))
        sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 1)
        for target in (renderer, DEVICE):
            sock.sendto(('M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n'
                         'MAN: "ssdp:discover"\r\nMX: 2\r\nST: '+target+'\r\n\r\n').encode(), GROUP)
        deadline = time.monotonic() + 2.6
        while time.monotonic() < deadline and len(found) < 40:
            sock.settimeout(max(0.01, deadline-time.monotonic()))
            try:
                packet, (host, _) = sock.recvfrom(8192)
            except socket.timeout:
                break
            if host == ip or ipaddress.ip_address(host) not in network:
                continue
            lines = packet.decode('latin1').splitlines()
            if not lines or not lines[0].startswith('HTTP/1.1 200'):
                continue
            headers = {k.lower(): v.strip() for k,v in (line.split(':',1) for line in lines[1:] if ':' in line)}
            kind = headers.get('st','').rsplit(':',1)[0].lower()
            if kind not in (renderer[:-2].lower(), DEVICE[:-2].lower()):
                continue
            player = kind == renderer[:-2].lower()
            if host not in found or player:
                found[host] = dict(player=player, identifier=headers.get('usn','').split('::')[0][:128], location=headers.get('location',''), server=headers.get('server','')[:100])
    def resolve(pair):
        host, info = pair
        info.update(device_details(host, info.pop('location')))
        return host, info
    with ThreadPoolExecutor(max_workers=8) as pool:
        return dict(pool.map(resolve, found.items()))


if __name__ == '__main__':
    import subprocess
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.connect(GROUP)
        ip = probe.getsockname()[0]
    interfaces = subprocess.check_output(['/sbin/ifconfig'], text=True)
    mask = re.search(r'inet '+re.escape(ip)+r' netmask (0x[0-9a-fA-F]+)', interfaces)[1]
    network = ipaddress.ip_network((ip, bin(int(mask, 16)).count("1")), strict=False)
    if not network.is_private:
        sys.exit('Se necesita una red privada')
    if sys.argv[1:] == ['--devices']:
        print(json.dumps(find_media(ip, network)))
        sys.exit(0)
    config = json.loads(sys.stdin.readline())
    nodes, children = catalog(config)
    uid = 'uuid:'+str(uuid.uuid5(uuid.NAMESPACE_DNS, socket.gethostname()+'.nautilus'))
    try:
        http = LocalServer((ip, 8896), Handler)
    except OSError:
        http = LocalServer((ip, 0), Handler)
    base = f'http://{ip}:{http.server_port}'
    docs = {'/device.xml': description(config['name'])}
    docs.update({'/'+s.split(':')[-2]+'.xml': scpd(s) for s in ACTIONS})
    threading.Thread(target=http.serve_forever, daemon=True).start()
    threading.Thread(target=watch_library, daemon=True).start()
    discover(ip)
