import io
import unittest
from streaming import transfer, pool, CHUNK

class ReadAhead(unittest.TestCase):
    def test_seek(self):
        src = io.BytesIO(bytes(range(251))*100000)
        src.seek(137)
        result = io.BytesIO()
        levels = []
        transfer(src, 20*CHUNK+37, result.write, levels.append)
        self.assertEqual(result.getvalue(),src.getvalue()[137:137+20*CHUNK+37])
        self.assertTrue(levels and all(0<=i<=100 for i in levels))

    def test_disconnect(self):
        def stop(data):
            raise BrokenPipeError()
        with self.assertRaises(BrokenPipeError):
            transfer(io.BytesIO(bytes(100*CHUNK)),100*CHUNK,stop,lambda n:None)
        for _ in range(4):
            self.assertTrue(pool.acquire(False))
        for _ in range(4):
            pool.release()
