"""Canonical local JSON storage with guarded, editable Org views."""
from contextlib import contextmanager
from dataclasses import dataclass
from datetime import date, timedelta
import fcntl
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import tempfile

STATES = ("未记录", "完美完成", "部分完成", "未完成", "跳过")
TASKS = "每日事项"
SUMMARY = "每日总结"
TASK_FILE = "tasks.checkin.org"
MEMORY_FILE = "memory.org"
FIELDS = {"心情": "mood", "精力": "energy", "今天想记下的事": "journal", SUMMARY: "summary"}
TEMPLATE = "#+TITLE: 固定事项\n\n在下面每行添加一个事项，建议写清完成标准。\n\n* 每日事项\n"
ROW = re.compile(r"^- (" + "|".join(map(re.escape, (*STATES, "已完成"))) + r") :: (.+)$")
XOURNAL_SOURCE = re.compile(r"^\[\[file:.*\.xopp\]", re.IGNORECASE)
XOURNAL_PREVIEW = re.compile(r"^\[\[file:previews/xournal-[^/]+/page-1\.png\]\]$")
TASK_DETAILS = {"reason": "  原因：", "note": "  记录："}


def task_detail(line):
    for field, prefix in TASK_DETAILS.items():
        if line.startswith(prefix):
            return field, line.removesuffix('\n')[len(prefix):]
    return None


class Conflict(ValueError):
    pass


def load(path):
    try:
        return path.read_bytes()
    except FileNotFoundError:
        return None


def digest(raw):
    return sha256(raw).hexdigest() if raw is not None else None


def section(text, title):
    matches = list(re.finditer(r"^\* " + re.escape(title) + r"[ \t]*(?:\n|\Z)", text, re.M))
    if len(matches) != 1:
        raise ValueError(f"文件必须有且只有一个「{title}」顶级标题")
    start = matches[0].end()
    tail = re.search(r"^\* ", text[start:], re.M)
    return start, start + tail.start() if tail else len(text)


def body(text, title):
    start, end = section(text, title)
    return text[start:end]


def summary_value(text):
    value = body(text, SUMMARY).strip('\n')
    return value[2:] if '\n' not in value and value.startswith('- ') else value


def format_summary(value):
    if not isinstance(value, str):
        raise ValueError("JSON 的每日总结必须是文本")
    if '\n' in value and re.search(r"^\* ", value, re.M):
        raise ValueError("JSON 的每日总结不能包含 Org 顶级标题")
    if value and '\n' not in value:
        value = '- ' + value
    return f"{value}\n\n" if value else "\n"


def project_summary(text, summary):
    if summary_value(text) == summary:
        return text
    start, end = section(text, SUMMARY)
    return text[:start] + format_summary(summary) + text[end:]


def day_path(root, day):
    return root / "days" / f"{day}.checkin.org"


def record_path(root, day):
    return root / "store" / (f"days/{day}.json" if day is not None else "tasks.json")


def org_path(root, day):
    return day_path(root, day) if day is not None else root / TASK_FILE


def split_journal(journal):
    """Separate generated Xournal links and their heading from journal prose."""
    lines = journal.split('\n')
    prose = []
    links = []
    for index, line in enumerate(lines):
        next_line = lines[index + 1] if index + 1 < len(lines) else ""
        if (XOURNAL_SOURCE.match(line) or XOURNAL_PREVIEW.fullmatch(line)
                or (line == "** 手写笔记" and XOURNAL_SOURCE.match(next_line))):
            links.append((index, line))
        else:
            prose.append((index, line))
    if links:
        while prose and prose[-1][1] == '':
            links.append(prose.pop())
        first_text = next((i for i, (_, line) in enumerate(prose) if line), len(prose))
        links.extend(prose[:first_text])
        prose = prose[first_text:]
    return '\n'.join(line for _, line in prose), sorted(links)


def journal_links_path(root, day, view_hash):
    return root / 'store' / 'journal-links' / str(day) / f'{view_hash}.txt'


def render_saved_view(root, day, envelope):
    data = envelope['data']
    if day is not None:
        sidecar = load(journal_links_path(root, day, envelope['view_sha256']))
        if sidecar is not None:
            lines = data['journal'].split('\n') if data['journal'] else []
            for entry in sidecar.decode().splitlines():
                index, line = entry.split('\t', 1)
                lines.insert(int(index), line)
            data = {**data, 'journal': '\n'.join(lines)}
    return render(day, data)


def read_org(day, text):
    headings = re.findall(r"^\* (.+)$", text, re.M)
    known = {TASKS} | (set(FIELDS) if day is not None else set())
    if any(title.strip() not in known for title in headings):
        raise ValueError("发现不支持的顶级标题；记录未导入。请把额外内容放在「今天想记下的事」下。")
    # Other Org markup inside these sections stays in their string fields.
    lines = body(text, TASKS).splitlines()
    tasks = []
    seen_details = set()
    for line in lines:
        if not line.strip():
            continue
        if day is None and line.startswith("- ") and line[2:].strip():
            tasks.append(line[2:].strip())
        elif day is not None and (match := ROW.fullmatch(line)):
            status, title = match.groups()
            tasks.append({"id": len(tasks) + 1, "title": title, "status": status,
                          **dict.fromkeys(TASK_DETAILS, "")})
            seen_details.clear()
        elif day is not None and tasks and (detail := task_detail(line)):
            field, value = detail
            if field in seen_details:
                raise ValueError("同一事项不能有重复的原因或记录行。")
            seen_details.add(field)
            tasks[-1][field] = value
        else:
            raise ValueError("「每日事项」中有无法识别的行。仅支持事项和以两个空格开头的「原因：」或「记录：」。")
    if day is None:
        return {"tasks": tasks}
    fields = {key: body(text, title).strip('\n') for title, key in FIELDS.items()}
    fields['summary'] = summary_value(text)
    return {"date": str(day), "tasks": tasks, **fields}


def render(day, data):
    if day is None:
        return TEMPLATE + ''.join(f"- {task}\n" for task in data['tasks'])
    checklist = ''.join(f"- {task['status']} :: {task['title']}\n" + ''.join(
        f"{prefix}{task[field]}\n" for field, prefix in TASK_DETAILS.items() if task.get(field)
    ) for task in data['tasks'])
    text = f"#+TITLE: {day} 日常记录\n\n* {TASKS}\n{checklist}\n"
    for title, key in FIELDS.items():
        value = data[key]
        text += f"* {title}\n"
        text += format_summary(value) if key == 'summary' else (f"{value}\n\n" if value else "\n")
    return text


def fresh(day, names):
    tasks = [{"id": index, "title": title, "status": "未记录", **dict.fromkeys(TASK_DETAILS, "")}
             for index, title in enumerate(names, 1)]
    return {"date": str(day), "tasks": tasks, **dict.fromkeys(FIELDS.values(), "")}


def atomic_write(path, content, verify, create_only):
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    temp = None
    try:
        with tempfile.NamedTemporaryFile(dir=path.parent, prefix=".checkin-", delete=False) as stream:
            temp = Path(stream.name)
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        verify()
        if create_only:
            try:
                os.link(temp, path)
            except FileExistsError as exc:
                raise Conflict("文件已被创建，请重试。") from exc
        else:
            os.replace(temp, path)
    finally:
        if temp is not None:
            temp.unlink(missing_ok=True)


@contextmanager
def locked(root):
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    (root / 'store').mkdir(exist_ok=True, mode=0o700)
    fd = os.open(root / 'store' / '.lock', os.O_CREAT | os.O_RDWR, 0o600)
    with os.fdopen(fd, 'rb') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def unchanged(path, expected):
    if load(path) != expected:
        raise Conflict(f"{path.name} 已变动。没有覆盖外部编辑；请刷新后重试。")


def emacs_editing(path):
    return os.path.lexists(path.with_name('.#' + path.name))


def remember(root, expected, note):
    """Append one confirmed memory while preserving the user's manual edits."""
    path = root / MEMORY_FILE

    def verify():
        if emacs_editing(path):
            raise Conflict("长期记忆正在 Emacs 中编辑，请先保存或撤销修改。")
        unchanged(path, expected)

    with locked(root):
        verify()
        text = expected.decode().rstrip('\n') if expected else "#+TITLE: Checkin 长期记忆"
        entry = f"- {note}"
        if entry not in text.splitlines():
            atomic_write(path, f"{text}\n\n{entry}\n".encode(), verify, expected is None)


def decode_record(day, raw):
    envelope = json.loads(raw)
    if envelope.get('schema_version') != 1 or not isinstance(envelope.get('data'), dict):
        raise ValueError("不支持的 CheckIn JSON 版本")
    if day is not None and envelope['data'].get('date') != str(day):
        raise ValueError("JSON 记录日期与文件名不一致")
    return envelope


@dataclass
class Snapshot:
    root: Path
    day: date | None
    path: Path
    original: bytes | None
    saved: bytes | None
    text: str
    data: dict
    dependency: 'Snapshot | None' = None


def snapshot(root, day):
    path = org_path(root, day)
    original = load(path)
    saved = load(record_path(root, day))
    dependency = None
    if saved is not None:
        envelope = decode_record(day, saved)
        if original is not None and digest(original) != envelope.get('view_sha256'):
            raise Conflict(f"{path.name} 含未同步的外部修改。为避免覆盖，请先保留修改并在 Emacs 中处理。")
        data = envelope['data']
        if day is not None:
            data = {**data, 'journal': split_journal(data['journal'])[0]}
    elif original is not None:
        data = read_org(day, original.decode())
        if day is not None:
            data['journal'] = split_journal(data['journal'])[0]
    elif day is None:
        data = {"tasks": []}
    else:
        dependency = snapshot(root, None)
        data = fresh(day, dependency.data['tasks'])
    text = (original.decode() if original is not None else
            render_saved_view(root, day, envelope) if saved is not None else render(day, data))
    if day is not None and original is not None and saved is not None:
        text = project_summary(text, data['summary'])
    return Snapshot(root, day, path, original, saved, text, data, dependency)


def check_current(snap, check_editor):
    if check_editor and emacs_editing(snap.path):
        raise Conflict("Emacs 正在编辑这份记录；请先保存或撤销未保存的编辑。")
    unchanged(snap.path, snap.original)
    unchanged(record_path(snap.root, snap.day), snap.saved)
    if snap.dependency is not None:
        check_current(snap.dependency, check_editor=True)


def store_view(snap, raw, data, *, check_editor):
    """Persist the canonical record before publishing its Org view. Caller holds the lock."""
    check_current(snap, check_editor)
    path = record_path(snap.root, snap.day)
    view_hash = digest(raw)
    if snap.day is not None:
        journal, links = split_journal(body(raw.decode(), "今天想记下的事").strip('\n'))
        data = {**data, 'journal': journal}
        if links:
            sidecar = journal_links_path(snap.root, snap.day, view_hash)
            if load(sidecar) is None:
                metadata = ''.join(f'{index}\t{line}\n' for index, line in links).encode()
                atomic_write(sidecar, metadata, lambda: check_current(snap, check_editor), True)
    envelope = {"schema_version": 1, "data": data, "view_sha256": view_hash}
    # The prior view's hash permits safe recovery if the process stops between the two writes.
    if raw != snap.original and snap.original is not None:
        envelope['previous_view_sha256'] = digest(snap.original)
    encoded = (json.dumps(envelope, ensure_ascii=False, indent=2) + '\n').encode()
    atomic_write(path, encoded, lambda: check_current(snap, check_editor), snap.saved is None)
    if raw != snap.original:
        atomic_write(snap.path, raw, lambda: unchanged(snap.path, snap.original), snap.original is None)


def open_view(root, day):
    """Create a missing projection or import an untouched legacy Org file."""
    with locked(root):
        path = org_path(root, day)
        raw = load(path)
        record = load(record_path(root, day))
        if record is not None and raw is not None:
            envelope = decode_record(day, record)
            if (digest(raw) != envelope.get('view_sha256') and
                    digest(raw) == envelope.get('previous_view_sha256') and not emacs_editing(path)):
                # A failed projection write left precisely the previous saved view, not user edits.
                current = Snapshot(root, day, path, raw, record, raw.decode(), envelope['data'])
                store_view(current, render_saved_view(root, day, envelope).encode(),
                           current.data, check_editor=True)
                return path
        snap = snapshot(root, day)
        legacy_links = day is not None and record is not None and split_journal(
            decode_record(day, record)['data']['journal'])[1]
        projected = snap.text.encode()
        if snap.saved is None or projected != snap.original or legacy_links:
            store_view(snap, projected, snap.data, check_editor=True)
        return snap.path


def save_view(root, day, expected, raw):
    """Emacs hands us its edited buffer and the hash it originally visited."""
    with locked(root):
        snap = snapshot(root, day)
        if digest(snap.original) != expected:
            raise Conflict("打开后记录已被更新，请保留当前编辑，刷新后再合并。")
        text = raw.decode()
        if day is not None and snap.saved is not None and snap.original is not None:
            old_summary = summary_value(snap.original.decode())
            json_summary = snap.data['summary']
            if old_summary != json_summary and summary_value(text) != json_summary:
                raise Conflict("JSON 的每日总结已更新，请保留当前编辑，重新打开记录后再合并。")
        data = read_org(day, text)
        if (raw != snap.original or snap.saved is None or
                (day is not None and split_journal(decode_record(day, snap.saved)['data']['journal'])[1])):
            store_view(snap, raw, data, check_editor=False)


def commit(snap, replacement, answer):
    if answer.strip() != "/save":
        return False
    data = read_org(snap.day, replacement)
    with locked(snap.root):
        store_view(snap, replacement.encode(), data, check_editor=True)
    return True


def history(root, day, count):
    result = []
    for n in range(count, 0, -1):
        earlier = day - timedelta(days=n)
        raw = load(record_path(root, earlier))
        if raw is not None:
            data = decode_record(earlier, raw)['data']
            summary = data['summary']
            journal, _ = split_journal(data.get('journal', ''))
            if summary.strip() or journal.strip():
                result.append({"日期": str(earlier), "总结": summary, "日记": journal})
    return result


def ai_context(root, snap, count):
    return {"日期": str(snap.day), "当天记录": snap.data, "历史记录": history(root, snap.day, count)}


def migrate(root):
    files = sorted((root / 'days').glob('*.checkin.org'))
    days = []
    for path in files:
        name = path.name.removesuffix('.checkin.org')
        try:
            day = date.fromisoformat(name)
        except ValueError:
            raise ValueError(f"无法识别记录日期：{path.name}") from None
        if str(day) != name:
            raise ValueError(f"无法识别记录日期：{path.name}")
        days.append(day)
    # Validate all legacy content before importing any of it.
    for day in [None, *days]:
        snapshot(root, day)
    for day in [None, *days]:
        open_view(root, day)
    return len(days)
