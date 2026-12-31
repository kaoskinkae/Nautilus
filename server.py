"""Small read-only UPnP AV server for the selected local library."""
import json, os, re, socket, sys, threading, time, uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from xml.sax.saxutils import escape
import xml.etree.ElementTree as ET
import ipaddress

DEVICE = 'urn:schemas-upnp-org:device:MediaServer:1'
CD = 'urn:schemas-upnp-org:service:ContentDirectory:1'
CM = 'urn:schemas-upnp-org:service:ConnectionManager:1'
GROUP = ('239.255.255.250', 1900)
SERVER = 'macOS/26 UPnP/1.0 Nautilus/0.1'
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

    for kind in ('Películas', 'Series'):
        category = add('0', kind)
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
        refresh(json.loads(line))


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
    return (f'<{tag} id="{key}" parentID="{parent}" restricted="1"{attrs}>'
            f'<dc:title>{escape(title)}</dc:title><upnp:class>object.{cls}</upnp:class>{res}</{tag}>')


def browse(args):
    key = args.get('ObjectID', '0')
    ids = [key] if args.get('BrowseFlag') == 'BrowseMetadata' else children[key]
    start = max(0, int(args.get('StartingIndex', 0)))
    count = max(0, int(args.get('RequestedCount', 0))) or len(ids)
    selected = ids[start:start+count]
    xml = ('<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
           'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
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


def description(name):
    services = ''
    for service in ACTIONS:
        label = service.split(':')[-2]
        services += (f'<service><serviceType>{service}</serviceType><serviceId>urn:upnp-org:serviceId:{label}</serviceId>'
                     f'<SCPDURL>/{label}.xml</SCPDURL><controlURL>/{label}</controlURL><eventSubURL>/{label}/event</eventSubURL></service>')
    return ('<root xmlns="urn:schemas-upnp-org:device-1-0" xmlns:dlna="urn:schemas-dlna-org:device-1-0">'
            '<specVersion><major>1</major><minor>0</minor></specVersion>'
            f'<device><deviceType>{DEVICE}</deviceType><friendlyName>{escape(name)}</friendlyName>'
            f'<manufacturer>kaoskinkae</manufacturer><modelName>Nautilus</modelName><UDN>{uid}</UDN>'
            f'<dlna:X_DLNADOC>DMS-1.50</dlna:X_DLNADOC><serviceList>{services}</serviceList></device></root>')


class Handler(BaseHTTPRequestHandler):
    server_version = SERVER

    def xml(self, body):
        data = ('<?xml version="1.0" encoding="utf-8"?>'+body).encode()
        self.send_response(200)
        self.send_header('Content-Type', 'text/xml; charset=utf-8')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(data)

    def activity(self, event):
        if __name__ == '__main__':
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
        if self.path in docs:
            self.activity('visit')
            return self.xml(docs[self.path])
        match = re.fullmatch('/video/([0-9]+)', self.path)
        file = match and nodes.get(match[1], (None, None, None))[2]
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
            self.send_header('Content-Type', MIME[file.suffix[1:].lower()])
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
                while remaining:
                    chunk = stream.read(min(remaining, 262144))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    remaining -= len(chunk)
    
            finally:
                self.activity('end')

    do_HEAD = do_GET


class LocalServer(ThreadingHTTPServer):
    def verify_request(self, request, address):
        request.settimeout(30)
        return ipaddress.ip_address(address[0]) in network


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
    parent = os.getppid()
    while parent == os.getppid() and parent != 1:
        notify = time.monotonic() >= next_notice
        if notify:
            next_notice = time.monotonic()+60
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
            if target not in ('ssdp:all', kind):
                continue
            usn = uid if kind == uid else uid+'::'+kind
            sock.sendto((f'{prefix}: {kind}\r\nUSN: {usn}\r\nLOCATION: {base}/device.xml\r\n'
                         f'SERVER: {SERVER}\r\nCACHE-CONTROL: max-age=180\r\n\r\n').encode(), address)
        if notify:
            print('Servidor activo · '+ip, flush=True)


if __name__ == '__main__':
    import subprocess
    config = json.loads(sys.stdin.readline())
    nodes, children = catalog(config)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.connect(GROUP)
        ip = probe.getsockname()[0]
    interfaces = subprocess.check_output(['/sbin/ifconfig'], text=True)
    mask = re.search(r'inet '+re.escape(ip)+r' netmask (0x[0-9a-fA-F]+)', interfaces)[1]
    network = ipaddress.ip_network((ip, bin(int(mask, 16)).count("1")), strict=False)
    if not network.is_private:
        sys.exit('Se necesita una red privada')
    uid = 'uuid:'+str(uuid.uuid5(uuid.NAMESPACE_DNS, socket.gethostname()+'.nautilus'))
    http = LocalServer((ip, 0), Handler)
    base = f'http://{ip}:{http.server_port}'
    docs = {'/device.xml': description(config['name'])}
    docs.update({'/'+s.split(':')[-2]+'.xml': scpd(s) for s in ACTIONS})
    threading.Thread(target=http.serve_forever, daemon=True).start()
    threading.Thread(target=watch_library, daemon=True).start()
    discover(ip)
