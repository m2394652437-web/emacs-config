import datetime
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'bin'))
import checkin
import checkin_store as store


class CheckinTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        (self.root / store.TASK_FILE).write_text(store.TEMPLATE + '- 阅读 10 分钟\n')
        self.day = datetime.date(2026, 8, 23)
        self.sample = {'updates': [{'id': 1, 'status': '跳过', 'reason': '昨晚没休息好。'}],
                       'notes': {'心情': '平静'}, 'summary': '今天心情平静。阅读主动跳过。'}

    def test_confirmation_is_required_and_expected_edits_are_written(self):
        snap = checkin.snapshot(self.root, self.day)
        candidate, preview = checkin.proposal(snap.text, self.sample)
        self.assertIn('原因：无 → 昨晚没休息好。', preview)
        self.assertFalse(checkin.commit(snap, candidate, '暂不保存'))
        self.assertFalse(snap.path.exists())
        self.assertFalse(store.record_path(self.root, self.day).exists())
        self.assertTrue(checkin.commit(snap, candidate, '/save'))
        saved = json.loads(store.record_path(self.root, self.day).read_text())['data']
        self.assertEqual(saved['tasks'][0]['reason'], '昨晚没休息好。')
        self.assertEqual(saved['mood'], '- 平静')
        self.assertEqual(saved['summary'], self.sample['summary'])
        self.assertEqual(store.summary_value(snap.path.read_text()), saved['summary'])
        self.assertIn('跳过 :: 阅读 10 分钟', snap.path.read_text())
        self.assertIn('* 心情\n- 平静', snap.path.read_text())

    def test_completion_note_is_previewed_saved_and_preserved(self):
        snap = store.snapshot(self.root, self.day)
        update = {'updates': [{'id': 1, 'status': '部分完成', 'note': '读了 15 分钟'}]}
        candidate, preview = checkin.proposal(snap.text, update)
        self.assertIn('记录：无 → 读了 15 分钟', preview)
        self.assertIn('  记录：读了 15 分钟\n', candidate)
        store.commit(snap, candidate, '/save')
        snap = store.snapshot(self.root, self.day)
        self.assertEqual(store.ai_context(self.root, snap, 7)['当天记录']['tasks'][0]['note'], '读了 15 分钟')
        candidate, _ = checkin.proposal(snap.text, {'updates': [{'id': 1, 'status': '部分完成'}]})
        self.assertEqual(candidate, snap.text)
        snap.path.unlink()
        store.open_view(self.root, self.day)
        self.assertIn('  记录：读了 15 分钟\n', snap.path.read_text())

    def test_changed_file_is_not_overwritten(self):
        initial = checkin.snapshot(self.root, self.day)
        checkin.commit(initial, initial.text, '/save')
        snap = checkin.snapshot(self.root, self.day)
        candidate, _ = checkin.proposal(snap.text, self.sample)
        changed = snap.text.replace('* 心情\n\n', '* 心情\n不想覆盖的文字\n\n')
        snap.path.write_text(changed)
        with self.assertRaises(checkin.Conflict):
            checkin.commit(snap, candidate, '/save')
        self.assertEqual(snap.path.read_text(), changed)

    def test_emacs_lock_is_not_overwritten(self):
        initial = checkin.snapshot(self.root, self.day)
        checkin.commit(initial, initial.text, '/save')
        snap = checkin.snapshot(self.root, self.day)
        snap.path.with_name('.#' + snap.path.name).symlink_to('other@host.123')
        with self.assertRaises(checkin.Conflict):
            checkin.commit(snap, snap.text + '新内容\n', '/save')
        self.assertEqual(snap.path.read_text(), initial.text)

    def test_history_includes_recent_journals_even_without_a_summary(self):
        for n in (0, 6, 7, 8):
            snap = checkin.snapshot(self.root, self.day - datetime.timedelta(days=n))
            text = snap.text.replace('* 今天想记下的事\n', f'* 今天想记下的事\n日记 {n}\n')
            if n != 6:
                text = text.replace('* 每日总结\n', f'* 每日总结\n总结 {n}\n')
            checkin.commit(snap, text, '/save')
        context = store.ai_context(self.root, store.snapshot(self.root, self.day), 7)
        self.assertEqual(context['当天记录']['journal'], '日记 0')
        self.assertEqual([(x['日记'], x['总结']) for x in context['历史记录']],
                         [('日记 7', '总结 7'), ('日记 6', '')])
        self.assertEqual([x['日记'] for x in store.history(self.root, self.day, 30)],
                         ['日记 8', '日记 7', '日记 6'])

    def test_review_responds_to_user_command_not_model_request(self):
        requests = []

        def fake_pi(context, conversation):
            self.assertEqual(context['日期'], str(self.day))
            requests.append(conversation[-1].get('用户') if conversation else None)
            return {'reply': '/save', 'proposal': self.sample}
        answers = iter(('/quit',))
        checkin.review(self.root, self.day, input_fn=lambda _: next(answers), model=fake_pi)
        self.assertFalse(requests)
        self.assertFalse(store.day_path(self.root, self.day).exists())
        answers = iter(('/preview', '/history 30', '/preview', '/history 0', '/save'))
        checkin.review(self.root, self.day, input_fn=lambda _: next(answers), model=fake_pi)
        self.assertTrue(store.day_path(self.root, self.day).exists())
        self.assertIn('生成预览', requests[0])
        self.assertIn('前 30 天', requests[-2])
        self.assertIn('生成预览', requests[-1])

    def test_long_term_memory_requires_confirmation_and_loads_in_later_reviews(self):
        memory_path = self.root / store.MEMORY_FILE
        note = "我更喜欢一次只讨论一个问题。"

        def offer(context, _conversation):
            self.assertEqual(context['个人长期记忆'], '')
            return {'reply': '可以记下这条偏好。', 'memory': note,
                    'proposal': self.sample}

        answers = iter(('', '/save'))
        checkin.review(self.root, self.day, input_fn=lambda _: next(answers), model=offer)
        self.assertFalse(memory_path.exists())

        answers = iter(('', '/remember', '/quit'))
        checkin.review(self.root, self.day, input_fn=lambda _: next(answers), model=offer)
        self.assertIn(note, memory_path.read_text())

        def later_review(context, _conversation):
            self.assertIn(note, context['个人长期记忆'])
            return {'reply': '我记得这条偏好。'}

        answers = iter(('', '/quit'))
        checkin.review(self.root, self.day + datetime.timedelta(days=1),
                       input_fn=lambda _: next(answers), model=later_review)

    def test_chatgpt_prompt_and_confirmed_import(self):
        memory = self.root / store.MEMORY_FILE
        memory.write_text('已有的长期记忆')
        session = checkin.web_review(self.root, self.day)
        for text in (str(self.day), '阅读 10 分钟', '已有的长期记忆', '导出签到复盘'):
            self.assertIn(text, session['prompt'])
        raw = '```json\n' + json.dumps({'reply': '可以保存', 'proposal': self.sample,
                                       'memory': '新记忆'}) + '\n```'
        preview = checkin.web_review_change(self.root, self.day, session['version'], raw, 'preview-review')
        self.assertIn('昨晚没休息好', preview['preview'])
        self.assertEqual(preview['memory'], '新记忆')
        self.assertFalse(store.day_path(self.root, self.day).exists())
        self.assertEqual(memory.read_text(), '已有的长期记忆')
        checkin.web_review_change(self.root, self.day, session['version'], raw, 'save-review')
        self.assertEqual(store.snapshot(self.root, self.day).data['summary'], self.sample['summary'])
        self.assertEqual(memory.read_text(), '已有的长期记忆')
        checkin.web_review_change(self.root, self.day, preview['memory_version'], raw, 'remember-review')
        self.assertIn('新记忆', memory.read_text())

    def test_chatgpt_import_rejects_stale_records_and_memory(self):
        session = checkin.web_review(self.root, self.day)
        raw = json.dumps({'reply': '可以保存', 'proposal': self.sample, 'memory': '新记忆'})
        preview = checkin.web_review_change(self.root, self.day, session['version'], raw, 'preview-review')
        path = store.open_view(self.root, self.day)
        with self.assertRaises(store.Conflict):
            checkin.web_review_change(self.root, self.day, session['version'], raw, 'save-review')
        self.assertIn('未记录', path.read_text())
        memory = self.root / store.MEMORY_FILE
        memory.write_text('手动修改')
        with self.assertRaises(store.Conflict):
            checkin.web_review_change(self.root, self.day, preview['memory_version'], raw, 'remember-review')
        self.assertEqual(memory.read_text(), '手动修改')

    def test_migration_preserves_org_bytes_and_can_rebuild_view(self):
        snap = store.snapshot(self.root, self.day)
        snap.path.parent.mkdir()
        original = snap.text.replace('* 心情\n', '* 心情\n平静\n').encode()
        snap.path.write_bytes(original)
        self.assertEqual(store.migrate(self.root), 1)
        self.assertEqual(snap.path.read_bytes(), original)
        snap.path.unlink()
        store.open_view(self.root, self.day)
        self.assertEqual(store.snapshot(self.root, self.day).data['mood'], '平静')
        self.assertIn('平静', snap.path.read_text())

    def test_emacs_save_and_pi_share_backend_without_overwriting_stale_view(self):
        path = store.open_view(self.root, self.day)
        original = path.read_bytes()
        old_hash = store.digest(original)
        edited = original.decode().replace('* 精力\n', '* 精力\n下午偏低\n').encode()
        store.save_view(self.root, self.day, old_hash, edited)
        self.assertEqual(store.snapshot(self.root, self.day).data['energy'], '下午偏低')
        with self.assertRaises(store.Conflict):
            store.save_view(self.root, self.day, old_hash, original)
        self.assertEqual(path.read_bytes(), edited)

    def test_existing_xournal_links_move_out_of_json_and_survive_view_rebuild(self):
        path = store.open_view(self.root, self.day)
        original = path.read_text().replace(
            "* 今天想记下的事\n\n",
            "* 今天想记下的事\n** 手写笔记\n"
            "[[file:/tmp/手写\\[笔记\\].xopp][手写笔记]]\n"
            "[[file:previews/xournal-test/page-1.png]]\n\n"
            "识别出来的文字。\n\n")
        path.write_text(original)
        record = store.record_path(self.root, self.day)
        record.write_text(json.dumps({
            'schema_version': 1,
            'view_sha256': store.digest(path.read_bytes()),
            'data': store.read_org(self.day, original),
        }))
        store.open_view(self.root, self.day)
        self.assertEqual(json.loads(record.read_text())['data']['journal'], "识别出来的文字。")
        self.assertNotIn(".xopp", record.read_text())
        self.assertNotIn(".png", record.read_text())
        self.assertEqual(path.read_text(), original)
        path.unlink()
        store.open_view(self.root, self.day)
        self.assertEqual(path.read_text(), original)

    def test_json_summary_is_projected_without_changing_other_org_sections(self):
        path = store.open_view(self.root, self.day)
        original = path.read_bytes()
        notes = original.replace("* 心情\n".encode(), "* 心情\n有精神。\n".encode())
        store.save_view(self.root, self.day, store.digest(original), notes)
        record = store.record_path(self.root, self.day)
        envelope = json.loads(record.read_text())
        envelope['data']['summary'] = "今天精力充足，完成了阅读。"
        record.write_text(json.dumps(envelope, ensure_ascii=False))
        with self.assertRaises(store.Conflict):
            store.save_view(self.root, self.day, store.digest(notes), notes)
        self.assertEqual(path.read_bytes(), notes)
        store.open_view(self.root, self.day)
        text = path.read_text()
        self.assertEqual(text, notes.decode().replace(
            "* 每日总结\n\n", "* 每日总结\n- 今天精力充足，完成了阅读。\n\n"))
        self.assertEqual(json.loads(record.read_text())['data']['summary'], store.summary_value(text))

    def test_preflight_leaves_invalid_legacy_file_and_store_untouched(self):
        path = store.day_path(self.root, self.day)
        path.parent.mkdir()
        original = store.snapshot(self.root, self.day).text + '\n* 额外内容\n要保留\n'
        path.write_text(original)
        with self.assertRaises(ValueError):
            store.migrate(self.root)
        self.assertEqual(path.read_text(), original)
        self.assertFalse((self.root / 'store').exists())


if __name__ == '__main__':
    unittest.main()
