"""Bounded history and paging. No desktop operations."""
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import bridge
from chat import Client


def identified(number, text, row=None):
    return dict(text=text, raw=text, badge='', sender='', stamp='', mine=False,
                itemId=str(10**18+number), rowId=row or f'row{number}')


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

    def test_removed_middle_row_and_new_tail_push_once(self):
        a,b,c,d=[identified(i,t) for i,t in enumerate('ABCD')]
        snapshot=self.worker('read')
        snapshot['messages']=[a,b,c]
        with patch.object(self.b,'worker',return_value=snapshot):
            self.assertEqual(self.b.refresh(),[])
            first=self.b.history[self.key]
            # QQ rebuilt its UIA nodes and reused a runtime ID for another item.
            snapshot['messages']=[dict(a,rowId='new'),dict(c,rowId=b['rowId']),d]
            events=self.b.refresh()
            self.assertEqual([event['raw_message'] for event in events],['D'])
            current=self.b.history[self.key]
            self.assertEqual([m.raw for m in current],list('ACD'))
            self.assertEqual([m.id for m in current[:2]],[first[0].id,first[2].id])
            self.assertEqual(current[-1].id,events[0]['message_id'])
            self.assertEqual(self.b.refresh(),[])
            self.assertEqual(self.b.payload,sum(m.size for m in current))

    def test_text_change_and_backfill_are_not_new_events(self):
        a,b,c,d=[identified(i,'ok') for i in range(4)]
        saved,_=bridge.merge_messages([], [a,c],False)
        changed=dict(c,text='updated',raw='updated',rowId='rebuilt')
        rows,fresh=bridge.merge_messages(saved,[a,b,changed,d],False)
        self.assertEqual([m.raw for m in rows],['ok','ok','updated','ok'])
        self.assertEqual([m.id for m in rows[::2]],[m.id for m in saved])
        self.assertEqual(len({m.id for m in rows}),4)
        self.assertEqual(fresh,[rows[-1]])
        again,fresh=bridge.merge_messages(rows,[a,b,changed,d],False)
        self.assertEqual(again,rows)
        self.assertFalse(fresh)

    def test_changed_history_page_preserves_both_cached_edges(self):
        a,b,c,d,e=[identified(i,t) for i,t in enumerate('ABCDE')]
        saved,_=bridge.merge_messages([], [a,b,c,d,e],False)
        replacement=identified(6,'C',row=c['rowId'])
        rows,fresh=bridge.merge_messages(saved,[b,replacement,d],True)
        self.assertEqual([m.raw for m in rows],list('ABCDE'))
        self.assertEqual(rows[:2]+rows[3:],saved[:2]+saved[3:])
        self.assertNotEqual(rows[2].id,saved[2].id)
        self.assertFalse(fresh)

    def test_live_row_ids_bridge_a_gap_without_item_ids(self):
        a,b,c,d=[dict(identified(i,t),itemId='') for i,t in enumerate('ABCD')]
        saved,_=bridge.merge_messages([], [a,b,c],False)
        rows,fresh=bridge.merge_messages(saved,[a,c,d],False)
        self.assertEqual([m.raw for m in rows],list('ACD'))
        self.assertEqual(rows[:2],[saved[0],saved[2]])
        self.assertEqual(fresh,[rows[-1]])

    def test_live_text_anchors_rebuilt_image_without_item_id(self):
        text=dict(identified(1,'anchor'),itemId='')
        image=dict(identified(2,''),itemId='',raw='[picture]',pictures=['p'],parts=[0])
        saved,_=bridge.merge_messages([], [image,text],False)
        rebuilt=dict(image,rowId='new',pictures=['new-picture'])
        rows,fresh=bridge.merge_messages(saved,[rebuilt,text],False)
        self.assertEqual([m.row_id for m in rows],['new',text['rowId']])
        self.assertEqual(rows[1].id,saved[1].id)
        self.assertNotEqual(rows[0].id,saved[0].id)
        self.assertFalse(fresh)

    def test_replaced_tail_on_latest_page_does_not_block_later_events(self):
        a,b,c,d,e=[identified(i,t) for i,t in enumerate('ABCDE')]
        saved,_=bridge.merge_messages([], [a,b,c],False,100)
        # The same partial read away from the bottom cannot invalidate C.
        partial,fresh=bridge.merge_messages(saved,[b,d],True,40)
        self.assertEqual([m.raw for m in partial],list('ABDC'))
        self.assertFalse(fresh)
        rows,fresh=bridge.merge_messages(saved,[b,d],False,100)
        self.assertEqual([m.raw for m in rows],list('ABD'))
        self.assertEqual(fresh,[rows[-1]])
        rows,fresh=bridge.merge_messages(rows,[b,d,e],False,100)
        self.assertEqual([m.raw for m in rows],list('ABDE'))
        self.assertEqual(fresh,[rows[-1]])

    def test_thumbnail_seeks_recorded_page_and_never_substitutes_a_similar_image(self):
        def photo(number):
            return dict(raw='[图片]',text='',stamp='',sender='',badge='',mine=False,
                        rowId='row'+number,pictures=['pic'+number],parts=[0],
                        itemId='100000000000000000'+number)
        initial=self.worker('read')
        initial.update(offset=23.5,messages=[photo('1'),photo('2')])
        latest=self.worker('read')
        with patch.object(self.b,'worker',side_effect=[initial,latest,dict(jpeg='first'),dict(jpeg='second')]) as worker:
            photos=self.request()['messages']
            self.request('latest')
            for msg in photos:
                result=self.client.request(dict(op='thumbnail',id=self.key,message=msg['id'],index=0))
                self.assertTrue(result['ok'])
                self.assertEqual(worker.call_args.kwargs['position'],23.5)
            self.assertEqual(worker.call_count,4)
            self.assertNotEqual(worker.call_args_list[2].kwargs['itemId'],worker.call_args_list[3].kwargs['itemId'])

    def test_partial_names_and_rebuilt_picture_in_overlapping_pages(self):
        # Three partial views and three full ones used to accumulate 71 rows.
        def page(first,last,short,photo):
            rows=[]
            for n in range(first,last+1):
                sender=f'user{n}'+('' if n==short else ' full')
                stamp='12:34' if n==3 else ''
                text='' if n==8 else f'line {n}'
                row=dict(text=text,stamp=stamp,badge='member',sender=sender,mine=False,
                         raw=stamp+sender+(text or '[图片]'))
                if n==8:
                    row.update(rowId='row'+photo,pictures=[photo],parts=[0])
                rows.append(row)
            return rows

        saved=[]
        for first,last,short,photo in [(3,13,0,'a'),(3,11,8,'b'),(3,11,0,'b'),
                                      (1,14,0,'b'),(1,14,8,'b'),(1,14,3,'b')]:
            saved,fresh=bridge.merge_messages(saved,page(first,last,short,photo),True)
        self.assertEqual(len(saved),14)
        self.assertEqual([m.raw for m in saved],[r['raw'] for r in page(1,14,3,'b')])
        self.assertEqual(saved[7].pictures,('b',))
        original=[m.id for m in saved]
        saved,fresh=bridge.merge_messages(saved,page(1,15,8,'c'),False)
        self.assertEqual(len(saved),15)
        self.assertEqual([m.display['text'] for m in fresh],['line 15'])
        self.assertEqual(saved[2].id,original[2])
        self.assertNotEqual(saved[7].id,original[7])
        self.assertEqual(saved[7].raw,page(8,8,8,'c')[0]['raw'])

    def test_similar_senders_and_genuine_repeats(self):
        def line(name,body='ok',row=''):
            return dict(raw=name+' '+body,sender=name,text=body,mine=False,
                        badge='',stamp='',rowId=row)
        a,b=line('A'),line('Alex')
        saved,_=bridge.merge_messages([], [a],False)
        saved,_=bridge.merge_messages(saved,[b],False)
        self.assertEqual(len(saved),2)
        saved,_=bridge.merge_messages([], [line('A',row='1'),line('A',row='2')],False)
        saved,fresh=bridge.merge_messages(saved,[line('A',row='2'),line('A',row='3')],False)
        self.assertEqual([m.row_id for m in saved],['1','2','3'])
        self.assertEqual(len(fresh),1)
        # Same live row, longer name, no surrounding text available.
        before=saved[-1].id
        saved,fresh=bridge.merge_messages(saved,[line('Alex',row='3')],False)
        self.assertEqual(saved[-1].id,before)
        self.assertEqual(saved[-1].raw,'Alex ok')
        self.assertFalse(fresh)
        self.assertEqual(len(saved),3)
        # A different sender with the same body is not a partial nickname.
        saved,_=bridge.merge_messages([], [line('A','x'),a,line('A','y')],False)
        saved,_=bridge.merge_messages(saved,[line('A','x'),line('B'),line('A','y')],False)
        self.assertEqual(len(saved),6)

    def test_unread_survives_paging_until_qq_reports_read(self):
        self.request()
        with patch.object(self.b,'worker',return_value=dict(rows=['B','C'],unread=[4,9],position=100)):
            self.request('contacts')
        self.assertEqual(self.b.unread,{bridge.uid('B'):4,bridge.uid('C'):9})
        with patch.object(self.b,'worker',return_value=self.worker('read')|dict(unread=[0,0])):
            self.request()
        self.assertEqual(self.b.unread,{bridge.uid('C'):9})
        self.b.remember_contacts(['C','C'],0,unread=[1,8])
        self.assertEqual(self.b.unread,{})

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

    def test_sender_updates_only_on_the_same_live_message(self):
        def line(identity, name, body="[小程序]", preview=True):
            return dict(raw=body, text=body, stamp="", sender=name, badge="", mine=False,
                        rowId=identity, preview=preview)
        saved,_=bridge.merge_messages([], [line("1","Alice")], False)
        original=saved[0].id
        for incoming,expected in [("", "Alice"), ("Group name", "Group name")]:
            saved,fresh=bridge.merge_messages(saved, [line("1", incoming)], False)
            self.assertFalse(fresh)
            self.assertEqual([(m.id,m.display["sender"]) for m in saved], [(original,expected)])
        saved,_=bridge.merge_messages(saved, [line("1","","[文件]")], False)
        self.assertEqual(saved[0].display["sender"],"")
        saved,_=bridge.merge_messages([], [line("2","Alice","ok",False)], False)
        updated=line("2","Group name","ok",False)
        updated["raw"]="Group name ok"
        saved,fresh=bridge.merge_messages(saved, [updated], False)
        self.assertFalse(fresh)
        self.assertEqual(saved[0].display["sender"],"Group name")
        saved,_=bridge.merge_messages([], [line("3","Alice","ok",False)], False)
        saved,_=bridge.merge_messages(saved, [line("4","Bob","ok",False)], False)
        self.assertEqual([m.display["sender"] for m in saved],["Alice","Bob"])

    def test_badges_only_come_from_the_same_message(self):
        card=dict(raw="[小程序]",text="[小程序]",stamp="12:00",sender="Alice",mine=False,
                  badge="LV.12",rowId="a",preview=True)
        saved,_=bridge.merge_messages([], [card], False)
        original=saved[0].id
        for badge,expected in [("Admin","LV.12 Admin"), ("","LV.12 Admin"),
                               ("LV.13","LV.13 Admin"), ("New title","LV.13 New title")]:
            saved,fresh=bridge.merge_messages(saved,[dict(card,badge=badge)],False)
            self.assertFalse(fresh)
            self.assertEqual([(m.id,m.display["badge"]) for m in saved],[(original,expected)])
        for conflict in [dict(sender="Bob"),dict(mine=True),dict(stamp="12:05"),
                         dict(text="[文件]"),dict(rowId="b")]:
            result,_=bridge.merge_messages(saved,[dict(card,badge="",**conflict)],False)
            self.assertEqual(result[-1].display["badge"],"")
        repeated=[dict(card,rowId=k) for k in ("a","b")]+[dict(card,rowId="c",badge="")]
        rows,_=bridge.merge_messages([],repeated,False)
        self.assertEqual([m.display["badge"] for m in rows],["LV.12","LV.12",""])

    def test_rebuilt_header_requires_the_same_qq_message_id(self):
        for media in [{},dict(pictures=["p"],parts=[0]),dict(videos=["v"],parts=[dict(video=0)])]:
            card=dict(raw="LV.8 Admin",text="" if media else "[卡片]",stamp="",sender="Alice",
                      mine=False,badge="LV.8 Admin",rowId="a",itemId="1234567890123456789",
                      preview=not media,**media)
            saved,_=bridge.merge_messages([], [card],False)
            rebuilt=dict(card,raw="",rowId="b",badge="",sender="")
            if media:
                rebuilt["pictures" if "pictures" in media else "videos"]=["rebuilt"]
            rows,fresh=bridge.merge_messages(saved,[rebuilt],False)
            self.assertFalse(fresh)
            self.assertEqual([(m.display["sender"],m.display["badge"]) for m in rows],
                             [("Alice","LV.8 Admin")])
            other=dict(rebuilt,rowId="a",itemId="1234567890123456790")
            rows,_=bridge.merge_messages(saved,[other],False)
            self.assertEqual(rows[-1].display["badge"],"")

    def test_preview_updates_in_place_and_repeated_placeholders_survive(self):
        def line(row_id,body="[未识别消息]",preview=True):
            return dict(raw=body,text=body,stamp="",sender="",badge="",mine=False,
                        rowId=row_id,preview=preview)
        rows=[line("a","[语音]"),line("b"),line("c")]
        saved,_=bridge.merge_messages([],rows,False)
        ids=[m.id for m in saved]
        rows[1]=line("b","[文件] example.txt")
        rows[2]=line("c","loaded",False)
        saved,new=bridge.merge_messages(saved,rows,False)
        self.assertEqual([m.id for m in saved],ids)
        self.assertFalse(new)
        self.assertEqual(saved[1].display["text"],"[文件] example.txt")
        self.assertNotIn("preview",saved[2].display)
        saved,_=bridge.merge_messages([], [line("a")],False)
        saved,new=bridge.merge_messages(saved,[line("b")],False)
        self.assertEqual([m.row_id for m in saved],["a","b"])
        self.assertEqual(len(new),1)
        saved,new=bridge.merge_messages(saved,[line("a"),line("b")],False)
        self.assertEqual(len(saved),2)
        self.assertFalse(new)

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
