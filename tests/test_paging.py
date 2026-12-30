"""Bounded history and paging. No desktop operations."""
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import bridge
from chat import Client


class Paging(unittest.TestCase):
    def setUp(self):
        self.title = 'A'
        self.rows = ['A','B']
        self.lines = ['3','4','5']
        self.offset = 100
        self.calls = []
        self.b = bridge.Bridge(self.worker)
        self.client = Client(self.b)
        self.key = bridge.uid('A')

    def worker(self, op, **args):
        self.calls.append((op,args))
        if op == 'page':
            direction = args['direction']
            if direction == 'contacts':
                return dict(rows=['B','C'],position=100)
            if direction == 'previous':
                return dict(rows=['D','A'],position=0)
            self.lines,self.offset = {
                'older': (['1','2','3'],40),
                'newer': (['2','3','4'],65),
                'latest': (['3','4','5'],100)
            }[direction]
        if op == 'open':
            self.title = args['title']
            self.rows = ['B','C']
            return dict(opened=True,title=self.title,session='1')
        return dict(session='1',title=self.title,rows=self.rows,position=20,
                    offset=self.offset,messages=[
                        dict(raw=t,text=t,stamp='',sender='',badge='',mine=False)
                        for t in self.lines])

    def request(self, direction=None):
        return self.client.request(dict(op='page' if direction else 'state',
                                        direction=direction,id=self.key))

    def texts(self,direction=None):
        return [m['text'] for m in self.request(direction)['messages']]

    def test_overlap_and_ids(self):
        initial=self.request()['messages']
        older=self.request('older')['messages']
        self.assertEqual(older[2:],initial)
        for direction in (None,'newer','latest',None):
            self.assertEqual(self.texts(direction),list('12345'))
        self.lines=['5','6','6']
        self.assertEqual(self.texts(),list('1234566'))
        self.assertEqual(self.texts(),list('1234566'))
        self.assertEqual(self.b.payload,14)

    def test_cached_contact_open_and_recheck(self):
        self.request()
        self.request('contacts')
        self.request('previous')
        state=self.request()
        self.assertEqual([c['name'] for c in state['chats']],list('DABC'))
        self.assertNotIn('contacts',state['pages'])
        target=bridge.uid('C')
        with self.assertRaises(ValueError):
            self.client.request(dict(op='page',id=target,direction='older'))
        result=self.client.request(dict(op='open',id=target))
        self.assertTrue(result['ok'])
        self.assertEqual(self.calls[-1][1]['position'],100)

    @patch('bridge.PER_CHAT',4)
    def test_directional_eviction(self):
        self.request()
        self.assertEqual(self.texts('older'),list('1234'))
        self.assertEqual(self.texts('latest'),list('2345'))

    @patch('bridge.MAX_CHATS',3)
    @patch('bridge.MAX_MESSAGES',4)
    def test_limits(self):
        self.request()
        self.request('contacts')
        self.request('previous')
        self.assertEqual(len(self.b.names),3)
        self.assertIn(self.key,self.b.names)
        self.title='B'
        self.b.sync()
        self.assertEqual(sum(map(len,self.b.history.values())),4)
        self.assertEqual(self.b.payload,8)
        with patch('bridge.MAX_BYTES',6):
            self.lines=['甲','乙','丙']
            self.b.sync()
            self.assertEqual(self.b.payload,6)
            self.assertEqual(self.b.history[self.b.current][0].raw,'丙')


if __name__=='__main__':
    unittest.main()
