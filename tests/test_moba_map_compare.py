"""Binary-reader checks use synthetic records, never the downloaded map."""
import struct
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from moba_map_compare import terrain, pathing, trees


class MapReaders(unittest.TestCase):
    def setUp(self):
        root=Path(__file__).resolve().parents[1]/'tmp'/'map-scale'
        root.mkdir(parents=True,exist_ok=True)
        self.tmp=tempfile.TemporaryDirectory(dir=root)
        self.directory=Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_terrain_dimensions_origin_and_truncation(self):
        p=self.directory/'terrain.w3e'
        header=b'W3E!'+struct.pack('<IcII',11,b'C',0,1)+b'Cgrs'
        header+=struct.pack('<I',0)+struct.pack('<IIff',3,2,-128,-64)
        point=struct.pack('<HHBBB',8192,8192,3,0,2)
        p.write_bytes(header+point*6)
        points,textures,origin=terrain(p)
        self.assertEqual(points.shape,(2,3))
        self.assertEqual(textures,['Cgrs'])
        self.assertEqual(origin,(-128,-64))
        p.write_bytes(p.read_bytes()[:-1])
        with self.assertRaises(ValueError):terrain(p)

    def test_pathing_flags_and_truncation(self):
        p=self.directory/'path.wpm'
        p.write_bytes(b'MP3W'+struct.pack('<III',0,2,2)+bytes([0,2,64,66]))
        self.assertEqual(pathing(p).tolist(),[[0,2],[64,66]])
        p.write_bytes(p.read_bytes()[:-1])
        with self.assertRaises(ValueError):pathing(p)

    def test_only_live_solid_trees_are_returned(self):
        p=self.directory/'trees.doo'
        def record(ident,flags,life):
            return struct.pack('<4sI7fBBI',ident,0,128,256,0,0,1,1,1,flags,life,1)
        p.write_bytes(b'W3do'+struct.pack('<III',7,11,4)+
            record(b'ATtr',2,100)+record(b'NTtw',1,100)+
            record(b'NTtw',2,0)+record(b'ARrk',2,100)+struct.pack('<II',0,0))
        result=trees(p,(0,0))
        self.assertEqual(len(result),1)
        self.assertEqual(result[0].tolist(),[1,2])
        p.write_bytes(p.read_bytes()[:-10])
        with self.assertRaises(ValueError):trees(p,(0,0))


if __name__=='__main__':unittest.main()
