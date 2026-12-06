from pathlib import Path
import tempfile
import unittest

import session_dispatch as dispatch
import session_watch as watch


class DispatchTests(unittest.TestCase):
    def test_one_worker_covers_both_streams_and_absent_cursor_is_due(self):
        with tempfile.TemporaryDirectory() as root:
            db = watch.database(Path(root))
            try:
                self.assertEqual(set(dispatch.deadlines(db).values()), {0})
                for key, due in [('wec',230),('wec/live',120),('fe',400),('f1',200)]:
                    db.execute("INSERT INTO checkpoints VALUES (?,1,'{}',0,?)", (key,due))
                self.assertEqual(dispatch.deadlines(db), {'f1':200,'f2':0,'f3':0,'wec':120,'fe':0,'indycar':0})
                calls = []
                def snapshot(series,now,state):
                    calls.append(series)
                    state['pollAfter'] = now+90
                    return []
                for key in ('wec/live','wec'):
                    watch.poll(db,'wec',130,snapshot,key)
                self.assertEqual(calls,['wec'])
                self.assertEqual(dispatch.deadlines(db)['wec'],220)
            finally:
                db.close()
