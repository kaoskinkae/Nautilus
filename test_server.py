from http.client import HTTPConnection
import tempfile
import unittest
from pathlib import Path
import server as s


class MediaTest(unittest.TestCase):
    def test_library(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            video = root / 'Serie A' / 'T1' / 'Uno & dos.mp4'
            video.parent.mkdir(parents=True)
            video.write_bytes(b'0123456789')
            s.nodes, s.children = s.catalog({'roots': {str(root): 'Series'},
                                             'files': {'Series': [str(video)]}})
            self.assertEqual(s.children["0"], ["1"])
            s.network = s.ipaddress.ip_network('127.0.0.0/8')
            s.uid = 'uuid:test'
            s.docs = {'/device.xml': s.description('Nautilus')}
            with s.LocalServer(('127.0.0.1', 0), s.Handler) as http:
                s.base = f'http://127.0.0.1:{http.server_port}'
                s.threading.Thread(target=http.serve_forever, daemon=True).start()
                try:
                    c = HTTPConnection('127.0.0.1', http.server_port, timeout=3)
                    c.request('GET', '/device.xml')
                    s.ET.fromstring(c.getresponse().read())
                    for service in s.ACTIONS:
                        s.ET.fromstring(s.scpd(service))
                    for key, title in enumerate(['Películas', 'Serie A', 'T1', 'Uno & dos']):
                        if not title:
                            continue
                        body = f'<Envelope><Body><u:Browse xmlns:u="{s.CD}"><ObjectID>{key}</ObjectID></u:Browse></Body></Envelope>'
                        c.request('POST', '/ContentDirectory', body)
                        result = s.ET.fromstring(c.getresponse().read()).find('.//Result')
                        self.assertEqual(s.ET.fromstring(result.text).find('.//{*}title').text, title)
                    earlier = video.with_name('A.mp4')
                    earlier.write_bytes(b'other')
                    revision = s.update_id
                    config = {'roots': {str(root): 'Series'}, 'files': {'Series': [str(earlier), str(video)]}}
                    s.refresh(config)
                    self.assertEqual(s.update_id, revision+1)
                    self.assertEqual(s.children['3'], ['5','4'])
                    s.refresh(config)
                    self.assertEqual(s.update_id, revision+1)
                    c.request('GET', '/video/4', headers={'Range': 'bytes=2-5'})
                    response = c.getresponse()
                    self.assertEqual((response.status, response.read()), (206, b'2345'))
                    for ext, mime in s.SUBTITLES.items():
                        video.with_suffix('.'+ext).write_bytes(b'caption')
                        url = '/subtitles/4.'+ext
                        self.assertIn(url, s.browse({'ObjectID':'3'})['Result'])
                        c.request('GET', url)
                        r = c.getresponse()
                        self.assertEqual((r.status, r.getheader('Content-Type'), r.read()), (200, mime, b'caption'))
                    earlier.with_suffix('.srt').symlink_to(video)
                    c.request('GET', '/subtitles/5.srt')
                    self.assertEqual(c.getresponse().status, 404)
                    c.request('GET', '/video/../server.py')
                    self.assertEqual(c.getresponse().status, 404)
                finally:
                    http.shutdown()


if __name__ == '__main__':
    unittest.main()
