// Zero-dependency single-pass O(N) Org parser core in Rust.
// Scans a UTF-8 buffer slice once with no regex engine and no backtracking.
// Produces flat C-ABI spans with 0-based Emacs character offsets relative to the slice.

#[repr(u32)]
#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub enum SpanKind {
    Bold = 1,
    Italic = 2,
    Underline = 3,
    Code = 4,
    Verbatim = 5,
    Strike = 6,
    Link = 7,
    HeadingTag = 8,
    RailBulletBranch = 9, // "├─"
    RailBulletLast = 10,  // "└─"
    RailBar = 11,         // "│"
    LinkHide = 12,        // invisible 'org-link range inside [[target][desc]]
    SpecialKeyword = 13,  // DEADLINE:, SCHEDULED:, CLOSED:, CLOCK:, :PROP:
    Table = 14,           // | ... | or +---+
    Drawer = 15,          // :PROPERTIES: / :END:
    Date = 16,            // <YYYY-MM-DD ...> or [YYYY-MM-DD ...]
    Todo = 17,            // TODO
    Done = 18,            // DONE
    Level1 = 19,
    Level2 = 20,
    Level3 = 21,
    Level4 = 22,
    Level5 = 23,
    Level6 = 24,
    Level7 = 25,
    Level8 = 26,
    DateActive = 27,      // <YYYY-MM-DD ...> -> org-modern-date-active
    DateInactive = 28,    // [YYYY-MM-DD ...] -> org-modern-date-inactive
    DateBracket = 29,     // display " " on '<','>','[',']'
    ListDash = 30,        // "-" -> "•"
    ListStar = 31,        // indented "*" -> "▹"
    CheckboxEmpty = 32,   // "[ ]" -> "▢"
    CheckboxDone = 33,    // "[X]" -> "▢✓"
    CheckboxPartial = 34, // "[-]" -> "▢–"
    Star1 = 40,           // ◉
    Star2 = 41,           // ○
    Star3 = 42,           // ◆
    Star4 = 43,           // ✳
    Star5 = 44,           // ✜
    Star6 = 45,           // ◇
    Star7 = 46,           // ✿
    Star8 = 47,           // ❀
    Star9 = 48,           // *
}

#[repr(C)]
#[derive(Copy, Clone, Debug)]
pub struct OrgSpan {
    pub kind: u32,
    pub char_start: u32,
    pub char_end: u32,
}

#[inline(always)]
fn is_utf8_lead(b: u8) -> bool {
    (b & 0xC0) != 0x80
}

#[inline(always)]
fn is_pre_boundary(b: u8) -> bool {
    matches!(
        b,
        b' ' | b'\t' | b'\n' | b'\r' | b'-' | b'(' | b'{' | b'\'' | b'"'
    )
}

#[inline(always)]
fn is_post_boundary(b: u8) -> bool {
    matches!(
        b,
        b' ' | b'\t'
            | b'\n'
            | b'\r'
            | b'-'
            | b'.'
            | b','
            | b';'
            | b':'
            | b'!'
            | b'?'
            | b'\''
            | b'"'
            | b')'
            | b'}'
            | b'['
    )
}

#[inline(always)]
fn emphasis_kind(marker: u8) -> Option<SpanKind> {
    match marker {
        b'*' => Some(SpanKind::Bold),
        b'/' => Some(SpanKind::Italic),
        b'_' => Some(SpanKind::Underline),
        b'=' => Some(SpanKind::Code),
        b'~' => Some(SpanKind::Verbatim),
        b'+' => Some(SpanKind::Strike),
        _ => None,
    }
}

#[inline(always)]
fn ascii_eq_ignore_case(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    a.iter()
        .zip(b.iter())
        .all(|(x, y)| x.to_ascii_lowercase() == *y)
}

struct LineMeta {
    start: usize,      // byte offset of line start
    end: usize,        // byte offset before '\n' (or slice len)
    char_start: u32,   // char offset of line start
    indent: usize,     // visual indent (spaces, or tab-expanded with tab_width=8)
    first_byte: usize, // byte offset of first non-blank char
    blank: bool,
    marker: u8,        // b'+', b'-', b'*', b'1' (numbered), or 0
    marker_char: u32,  // char offset of marker
}

fn scan_lines(bytes: &[u8]) -> Vec<LineMeta> {
    let mut lines = Vec::with_capacity(bytes.len() / 32 + 1);
    let mut i = 0usize;
    let mut char_pos = 0u32;

    while i < bytes.len() {
        let start = i;
        let line_char_start = char_pos;
        let mut first_byte = i;
        let mut indent = 0usize;
        let mut found_non_blank = false;
        let mut marker_char = line_char_start;

        while i < bytes.len() && bytes[i] != b'\n' {
            let b = bytes[i];
            if !found_non_blank {
                if b == b' ' {
                    indent += 1;
                    marker_char += 1;
                } else if b == b'\t' {
                    indent = (indent + 8) & !7;
                    marker_char += 1;
                } else {
                    found_non_blank = true;
                    first_byte = i;
                }
            }
            if is_utf8_lead(b) {
                char_pos += 1;
            }
            i += 1;
        }
        let end = i;
        if i < bytes.len() && bytes[i] == b'\n' {
            i += 1;
            char_pos += 1;
        }

        let blank = !found_non_blank;
        let mut marker = 0u8;
        if !blank && first_byte < end {
            let c = bytes[first_byte];
            if (c == b'+' || c == b'-' || c == b'*')
                && first_byte + 1 < end
                && (bytes[first_byte + 1] == b' ' || bytes[first_byte + 1] == b'\t')
            {
                marker = c;
            } else if c.is_ascii_digit() {
                let mut k = first_byte + 1;
                while k < end && bytes[k].is_ascii_digit() {
                    k += 1;
                }
                if k + 1 < end
                    && (bytes[k] == b'.' || bytes[k] == b')')
                    && (bytes[k + 1] == b' ' || bytes[k + 1] == b'\t')
                {
                    marker = b'1';
                }
            }
        }

        lines.push(LineMeta {
            start,
            end,
            char_start: line_char_start,
            indent,
            first_byte,
            blank,
            marker,
            marker_char,
        });
    }
    lines
}

fn find_char_at_column(bytes: &[u8], line: &LineMeta, target_col: usize) -> Option<u32> {
    let mut col = 0usize;
    let mut char_pos = line.char_start;
    let mut i = line.start;
    while i < line.end {
        if col == target_col && bytes[i] == b' ' {
            return Some(char_pos);
        }
        if col > target_col {
            return None;
        }
        let b = bytes[i];
        if b == b'\t' {
            col = (col + 8) & !7;
        } else if is_utf8_lead(b) {
            col += 1;
        }
        if is_utf8_lead(b) {
            char_pos += 1;
        }
        i += 1;
    }
    None
}

#[inline(always)]
fn heading_level(bytes: &[u8], line: &LineMeta) -> usize {
    if line.blank || line.first_byte != line.start || bytes[line.start] != b'*' {
        return 0;
    }
    let mut i = line.start;
    while i < line.end && bytes[i] == b'*' {
        i += 1;
    }
    if i < line.end && bytes[i] == b' ' {
        i - line.start
    } else {
        0
    }
}

#[inline(always)]
fn is_table_line(bytes: &[u8], line: &LineMeta) -> bool {
    if line.blank {
        return false;
    }
    let s = &bytes[line.first_byte..line.end];
    s[0] == b'|' || (s.len() >= 3 && s[0] == b'+' && s[1] == b'-' && (s[2] == b'-' || s[2] == b'+'))
}

#[inline(always)]
fn is_date_prefix(bytes: &[u8], i: usize, end: usize) -> bool {
    // Matches YYYY-MM-DD right after '<' or '['
    if i + 10 > end {
        return false;
    }
    let s = &bytes[i..i + 10];
    s[4] == b'-'
        && s[7] == b'-'
        && s[0].is_ascii_digit()
        && s[1].is_ascii_digit()
        && s[2].is_ascii_digit()
        && s[3].is_ascii_digit()
        && s[5].is_ascii_digit()
        && s[6].is_ascii_digit()
        && s[8].is_ascii_digit()
        && s[9].is_ascii_digit()
}

#[inline(always)]
fn is_word_boundary_left(bytes: &[u8], i: usize, start: usize) -> bool {
    i == start || !bytes[i - 1].is_ascii_alphanumeric()
}

#[inline(always)]
fn match_planning_keyword(bytes: &[u8], i: usize, end: usize) -> Option<u32> {
    let rem = &bytes[i..end];
    if rem.len() >= 9 && &rem[..9] == b"DEADLINE:" {
        return Some(9);
    }
    if rem.len() >= 10 && &rem[..10] == b"SCHEDULED:" {
        return Some(10);
    }
    if rem.len() >= 7 && &rem[..7] == b"CLOSED:" {
        return Some(7);
    }
    if rem.len() >= 6 && &rem[..6] == b"CLOCK:" {
        return Some(6);
    }
    None
}

fn block_directive_kind(bytes: &[u8], line: &LineMeta) -> i32 {
    // Returns +1 for #+begin_src / #+begin_example, -1 for #+end_src / #+end_example, 0 otherwise
    if line.blank || line.end - line.first_byte < 9 {
        return 0;
    }
    let s = &bytes[line.first_byte..line.end];
    if s[0] != b'#' || s[1] != b'+' {
        return 0;
    }
    let rest = &s[2..];
    if rest.len() >= 9 && ascii_eq_ignore_case(&rest[..9], b"begin_src") {
        return 1;
    }
    if rest.len() >= 13 && ascii_eq_ignore_case(&rest[..13], b"begin_example") {
        return 1;
    }
    if rest.len() >= 7 && ascii_eq_ignore_case(&rest[..7], b"end_src") {
        return -1;
    }
    if rest.len() >= 11 && ascii_eq_ignore_case(&rest[..11], b"end_example") {
        return -1;
    }
    0
}

fn is_drawer_boundary(bytes: &[u8], line: &LineMeta) -> i32 {
    if line.blank {
        return 0;
    }
    let s = &bytes[line.first_byte..line.end];
    if s.len() >= 12 && ascii_eq_ignore_case(&s[..12], b":properties:") {
        return 1;
    }
    if s.len() >= 5 && ascii_eq_ignore_case(&s[..5], b":end:") {
        return -1;
    }
    0
}

fn scan_inline_line(bytes: &[u8], line: &LineMeta, out: &mut Vec<OrgSpan>) {
    let start = line.first_byte;
    let end = line.end;
    let mut i = start;
    let mut char_pos = line.marker_char;

    // Fast table line check: | ... | or +---+
    if is_table_line(bytes, line) {
        let mut line_chars = 0u32;
        for &b in &bytes[start..end] {
            if is_utf8_lead(b) {
                line_chars += 1;
            }
        }
        out.push(OrgSpan {
            kind: SpanKind::Table as u32,
            char_start: line.marker_char,
            char_end: line.marker_char + line_chars,
        });
        return;
    }

    // Fast list bullet & checkbox detection (zero regex)
    if line.marker == b'-' {
        out.push(OrgSpan {
            kind: SpanKind::ListDash as u32,
            char_start: line.marker_char,
            char_end: line.marker_char + 1,
        });
    } else if line.marker == b'*' && line.first_byte > line.start {
        out.push(OrgSpan {
            kind: SpanKind::ListStar as u32,
            char_start: line.marker_char,
            char_end: line.marker_char + 1,
        });
    }
    if line.marker != 0 {
        let mut cb = start + 1;
        if line.marker == b'1' {
            while cb < end && (bytes[cb].is_ascii_digit() || bytes[cb] == b'.' || bytes[cb] == b')') {
                cb += 1;
            }
        }
        while cb < end && (bytes[cb] == b' ' || bytes[cb] == b'\t') {
            cb += 1;
        }
        if cb + 3 <= end && bytes[cb] == b'[' && bytes[cb + 2] == b']'
            && (cb + 3 == end || bytes[cb + 3] == b' ' || bytes[cb + 3] == b'\t')
        {
            let ck = match bytes[cb + 1] {
                b' ' => Some(SpanKind::CheckboxEmpty),
                b'X' => Some(SpanKind::CheckboxDone),
                b'-' => Some(SpanKind::CheckboxPartial),
                _ => None,
            };
            if let Some(kind) = ck {
                let cb_char = line.marker_char + (cb - start) as u32;
                out.push(OrgSpan {
                    kind: kind as u32,
                    char_start: cb_char,
                    char_end: cb_char + 3,
                });
            }
        }
    }

    // Heading level + TODO/DONE + tags at EOL: " :tag1:tag2:"
    let hlevel = heading_level(bytes, line);
    if hlevel > 0 {
        let mut line_chars = 0u32;
        for &b in &bytes[start..end] {
            if is_utf8_lead(b) {
                line_chars += 1;
            }
        }
        let lvl_kind = SpanKind::Level1 as u32 + ((hlevel - 1) % 8) as u32;
        out.push(OrgSpan {
            kind: lvl_kind,
            char_start: line.marker_char,
            char_end: line.marker_char + line_chars,
        });
        // org-modern-star symbol replacing all leading '*' (matches org-modern-hide-stars='leading)
        let star_idx = (hlevel - 1).min(8) as u32;
        out.push(OrgSpan {
            kind: SpanKind::Star1 as u32 + star_idx,
            char_start: line.marker_char,
            char_end: line.marker_char + hlevel as u32,
        });

        // TODO / DONE right after "*+ "
        let mut kw_pos = start + hlevel;
        while kw_pos < end && (bytes[kw_pos] == b' ' || bytes[kw_pos] == b'\t') {
            kw_pos += 1;
        }
        if kw_pos + 4 <= end
            && (&bytes[kw_pos..kw_pos + 4] == b"TODO" || &bytes[kw_pos..kw_pos + 4] == b"DONE")
            && (kw_pos + 4 == end || bytes[kw_pos + 4] == b' ' || bytes[kw_pos + 4] == b'\t')
        {
            let kw_char = line.marker_char + (kw_pos - start) as u32; // stars + ASCII spaces
            out.push(OrgSpan {
                kind: if bytes[kw_pos] == b'T' {
                    SpanKind::Todo as u32
                } else {
                    SpanKind::Done as u32
                },
                char_start: kw_char,
                char_end: kw_char + 4,
            });
        }

        let mut te = end;
        while te > start && (bytes[te - 1] == b' ' || bytes[te - 1] == b'\t') {
            te -= 1;
        }
        if te > start && bytes[te - 1] == b':' {
            let mut ts = te - 1;
            let mut valid = true;
            let mut colon_count = 1usize;
            while ts > start {
                let c = bytes[ts - 1];
                if c == b':' {
                    colon_count += 1;
                    ts -= 1;
                } else if c == b' ' || c == b'\t' {
                    break;
                } else if c.is_ascii_alphanumeric() || c == b'_' || c == b'@' || c == b'#' || c == b'%' {
                    ts -= 1;
                } else {
                    valid = false;
                    break;
                }
            }
            if valid && colon_count >= 2 && ts > start && (bytes[ts - 1] == b' ' || bytes[ts - 1] == b'\t') {
                let mut cs = line.marker_char;
                for &b in &bytes[start..ts] {
                    if is_utf8_lead(b) {
                        cs += 1;
                    }
                }
                let mut ce = cs;
                for &b in &bytes[ts..te] {
                    if is_utf8_lead(b) {
                        ce += 1;
                    }
                }
                out.push(OrgSpan {
                    kind: SpanKind::HeadingTag as u32,
                    char_start: cs,
                    char_end: ce,
                });
            }
        }
    }

    while i < end {
        let b = bytes[i];

        // Planning keywords: DEADLINE:, SCHEDULED:, CLOSED:, CLOCK:
        if (b == b'D' || b == b'S' || b == b'C') && is_word_boundary_left(bytes, i, start) {
            if let Some(kw_len) = match_planning_keyword(bytes, i, end) {
                out.push(OrgSpan {
                    kind: SpanKind::SpecialKeyword as u32,
                    char_start: char_pos,
                    char_end: char_pos + kw_len,
                });
                i += kw_len as usize;
                char_pos += kw_len;
                continue;
            }
        }

        // Fast timestamp/date scan: <YYYY-MM-DD...> or [YYYY-MM-DD...]
        if (b == b'<' || b == b'[') && is_date_prefix(bytes, i + 1, end) {
            let closer = if b == b'<' { b'>' } else { b']' };
            let mut j = i + 11;
            let mut c_delta = 11u32;
            let mut close = None;
            while j < end {
                let cj = bytes[j];
                if cj == closer {
                    close = Some((j + 1, c_delta + 1));
                    break;
                }
                if cj == b'\n' || cj == b'<' || cj == b'[' {
                    break;
                }
                if is_utf8_lead(cj) {
                    c_delta += 1;
                }
                j += 1;
            }
            if let Some((next_i, span_chars)) = close {
                let active = b == b'<';
                out.push(OrgSpan {
                    kind: if active {
                        SpanKind::DateActive as u32
                    } else {
                        SpanKind::DateInactive as u32
                    },
                    char_start: char_pos,
                    char_end: char_pos + span_chars,
                });
                // Match org-modern--timestamp: replace '<'/'>' or '['/']' with " ".
                out.push(OrgSpan {
                    kind: SpanKind::DateBracket as u32,
                    char_start: char_pos,
                    char_end: char_pos + 1,
                });
                out.push(OrgSpan {
                    kind: SpanKind::DateBracket as u32,
                    char_start: char_pos + span_chars - 1,
                    char_end: char_pos + span_chars,
                });
                i = next_i;
                char_pos += span_chars;
                continue;
            }
        }

        // Fast link scan: [[target][desc]] or [[target]]
        if b == b'[' && i + 1 < end && bytes[i + 1] == b'[' {
            let mut j = i + 2;
            let mut sep: Option<(usize, u32)> = None; // char offset right after "]["
            let mut close = None;
            let mut c_delta = 2u32;
            while j + 1 < end {
                if sep.is_none() && bytes[j] == b']' && bytes[j + 1] == b'[' {
                    sep = Some((j + 2, c_delta + 2));
                    j += 2;
                    c_delta += 2;
                    continue;
                }
                if bytes[j] == b']' && bytes[j + 1] == b']' {
                    close = Some((j + 2, c_delta + 2));
                    break;
                }
                if is_utf8_lead(bytes[j]) {
                    c_delta += 1;
                }
                j += 1;
            }
            if let Some((next_i, span_chars)) = close {
                let link_start = char_pos;
                let link_end = char_pos + span_chars;
                out.push(OrgSpan {
                    kind: SpanKind::Link as u32,
                    char_start: link_start,
                    char_end: link_end,
                });
                if let Some((_sep_i, sep_chars)) = sep {
                    // Hide "[[target][" and trailing "]]"
                    out.push(OrgSpan {
                        kind: SpanKind::LinkHide as u32,
                        char_start: link_start,
                        char_end: link_start + sep_chars,
                    });
                    out.push(OrgSpan {
                        kind: SpanKind::LinkHide as u32,
                        char_start: link_end - 2,
                        char_end: link_end,
                    });
                } else {
                    // Bare link [[target]]: hide "[[" and "]]"
                    out.push(OrgSpan {
                        kind: SpanKind::LinkHide as u32,
                        char_start: link_start,
                        char_end: link_start + 2,
                    });
                    out.push(OrgSpan {
                        kind: SpanKind::LinkHide as u32,
                        char_start: link_end - 2,
                        char_end: link_end,
                    });
                }
                i = next_i;
                char_pos = link_end;
                continue;
            }
        }

        // Emphasis scan: *bold* /italic/ _underline_ =code= ~verbatim~ +strike+
        if let Some(kind) = emphasis_kind(b) {
            let pre_ok = i == line.start || is_pre_boundary(bytes[i - 1]);
            let next_ok = i + 1 < end && bytes[i + 1] != b' ' && bytes[i + 1] != b'\t' && bytes[i + 1] != b;
            if pre_ok && next_ok {
                let mut j = i + 1;
                let mut c_delta = 1u32;
                let mut matched = None;
                while j < end {
                    let cj = bytes[j];
                    if cj == b
                        && bytes[j - 1] != b' '
                        && bytes[j - 1] != b'\t'
                        && (j + 1 == end || is_post_boundary(bytes[j + 1]))
                    {
                        matched = Some((j + 1, c_delta + 1));
                        break;
                    }
                    if is_utf8_lead(cj) {
                        c_delta += 1;
                    }
                    j += 1;
                }
                if let Some((next_i, span_chars)) = matched {
                    out.push(OrgSpan {
                        kind: kind as u32,
                        char_start: char_pos,
                        char_end: char_pos + span_chars,
                    });
                    i = next_i;
                    char_pos += span_chars;
                    continue;
                }
            }
        }

        if is_utf8_lead(b) {
            char_pos += 1;
        }
        i += 1;
    }
}

// Presence bitmask returned alongside spans so Elisp skips zero-hit regexes.
pub const HAS_META_BLOCK: u32 = 1 << 0; // "#+"
pub const HAS_FOOTNOTE:   u32 = 1 << 1; // "[fn:"
pub const HAS_HR:         u32 = 1 << 2; // "-----"
pub const HAS_TABLE:      u32 = 1 << 3; // "|" or "+-"
pub const HAS_CHECKBOX:   u32 = 1 << 4; // "[ ]", "[X]", "[-]"
pub const HAS_PRIORITY:   u32 = 1 << 5; // "[#"
pub const HAS_TARGET:     u32 = 1 << 6; // "<<"
pub const HAS_EXPORT:     u32 = 1 << 7; // "@@"
pub const HAS_PROGRESS:   u32 = 1 << 8; // "%]" or "/]" or digits in []
pub const HAS_DESC_LIST:  u32 = 1 << 9; // "::"
pub const HAS_TEX_OR_ENT: u32 = 1 << 10; // "$" or "\" or "{"
pub const HAS_ARCHIVE:    u32 = 1 << 11; // ":ARCHIVE:"
pub const HAS_DATE_RANGE: u32 = 1 << 12; // "--<" or "--["
pub const HAS_HEADING:    u32 = 1 << 13; // leading "* "
pub const HAS_LIST_DASH:  u32 = 1 << 14; // leading "- " or "* "
pub const HAS_TODO:       u32 = 1 << 15; // "TODO" or "DONE"

#[inline(always)]
fn compute_presence_mask(bytes: &[u8]) -> u32 {
    let mut mask = 0u32;
    let len = bytes.len();
    let mut i = 0usize;
    while i < len {
        let b = bytes[i];
        match b {
            b'#' => {
                if i + 1 < len && bytes[i + 1] == b'+' {
                    mask |= HAS_META_BLOCK;
                }
            }
            b'[' => {
                if i + 1 < len {
                    let n = bytes[i + 1];
                    if n == b'f' && i + 3 < len && bytes[i + 2] == b'n' && bytes[i + 3] == b':' {
                        mask |= HAS_FOOTNOTE;
                    } else if n == b'#' {
                        mask |= HAS_PRIORITY;
                    } else if i + 2 < len
                        && (n == b' ' || n == b'X' || n == b'-')
                        && bytes[i + 2] == b']'
                    {
                        mask |= HAS_CHECKBOX;
                    } else if n.is_ascii_digit() || n == b'%' || n == b'/' {
                        mask |= HAS_PROGRESS;
                    }
                }
            }
            b'-' => {
                if i + 4 < len
                    && bytes[i + 1] == b'-'
                    && bytes[i + 2] == b'-'
                    && bytes[i + 3] == b'-'
                    && bytes[i + 4] == b'-'
                {
                    mask |= HAS_HR;
                } else if i + 2 < len
                    && bytes[i + 1] == b'-'
                    && (bytes[i + 2] == b'<' || bytes[i + 2] == b'[')
                {
                    mask |= HAS_DATE_RANGE;
                }
                if i + 1 < len && (bytes[i + 1] == b' ' || bytes[i + 1] == b'\t') {
                    mask |= HAS_LIST_DASH;
                }
            }
            b'|' => mask |= HAS_TABLE,
            b'+' => {
                if i + 1 < len && bytes[i + 1] == b'-' {
                    mask |= HAS_TABLE;
                }
            }
            b'<' => {
                if i + 1 < len && bytes[i + 1] == b'<' {
                    mask |= HAS_TARGET;
                }
            }
            b'@' => {
                if i + 1 < len && bytes[i + 1] == b'@' {
                    mask |= HAS_EXPORT;
                }
            }
            b':' => {
                if i + 1 < len && bytes[i + 1] == b':' {
                    mask |= HAS_DESC_LIST;
                } else if i + 8 < len && &bytes[i..i + 9] == b":ARCHIVE:" {
                    mask |= HAS_ARCHIVE;
                }
            }
            b'$' | b'\\' | b'{' => mask |= HAS_TEX_OR_ENT,
            b'*' => {
                if i + 1 < len && (bytes[i + 1] == b' ' || bytes[i + 1] == b'\t') {
                    mask |= HAS_HEADING | HAS_LIST_DASH;
                }
            }
            b'T' => {
                if i + 3 < len && &bytes[i..i + 4] == b"TODO" {
                    mask |= HAS_TODO;
                }
            }
            b'D' => {
                if i + 3 < len && &bytes[i..i + 4] == b"DONE" {
                    mask |= HAS_TODO;
                }
            }
            _ => {}
        }
        i += 1;
    }
    mask
}

/// Core entry point: parses UTF-8 `ptr[..len]` in a single linear pass.
/// Writes up to `out_cap` `OrgSpan` records into `out_ptr` and returns the
/// total number of spans written. Also writes the presence bitmask into `out_mask`
/// when non-null.
#[no_mangle]
pub unsafe extern "C" fn org_parser_scan(
    ptr: *const u8,
    len: usize,
    flags: u32,
    out_ptr: *mut OrgSpan,
    out_cap: usize,
    out_mask: *mut u32,
) -> usize {
    if ptr.is_null() || len == 0 || out_ptr.is_null() || out_cap == 0 {
        if !out_mask.is_null() {
            *out_mask = 0;
        }
        return 0;
    }
    let bytes = std::slice::from_raw_parts(ptr, len);
    if !out_mask.is_null() {
        *out_mask = compute_presence_mask(bytes);
    }
    let do_rails = (flags & 1) != 0;
    let do_inline = (flags & 2) != 0;

    let lines = scan_lines(bytes);
    let mut spans: Vec<OrgSpan> = Vec::with_capacity(lines.len());

    // Precompute `is_last` for every `+` line in a single backward pass (O(N), zero backtracking!)
    let mut is_last_plus: Vec<bool> = Vec::new();
    if do_rails {
        is_last_plus.resize(lines.len(), false);
        // stack of (indent, seen_plus_at_this_indent)
        let mut future_plus: Vec<usize> = Vec::new();
        for idx in (0..lines.len()).rev() {
            let line = &lines[idx];
            if line.blank {
                continue;
            }
            while let Some(&top_ind) = future_plus.last() {
                if top_ind > line.indent {
                    future_plus.pop();
                } else {
                    break;
                }
            }
            let same_has_plus = future_plus.last().copied() == Some(line.indent);
            if line.marker == b'+' {
                is_last_plus[idx] = !same_has_plus;
                if !same_has_plus {
                    future_plus.push(line.indent);
                }
            } else {
                // Any non-`+` item or plain text at this indent terminates earlier `+` siblings.
                if same_has_plus {
                    future_plus.pop();
                }
            }
        }
    }

    // Forward pass: emit rails + inline spans
    // active_rails: stack of (indent, draw_rail_bool)
    let mut active_rails: Vec<(usize, bool)> = Vec::new();
    let mut in_block = false;
    let mut in_drawer = false;

    for (idx, line) in lines.iter().enumerate() {
        if do_rails {
            if !line.blank {
                while let Some(&(top_ind, _)) = active_rails.last() {
                    if top_ind >= line.indent {
                        active_rails.pop();
                    } else {
                        break;
                    }
                }
            }
            if !active_rails.is_empty() {
                for &(col, draw) in &active_rails {
                    if draw {
                        if let Some(pos) = find_char_at_column(bytes, line, col) {
                            spans.push(OrgSpan {
                                kind: SpanKind::RailBar as u32,
                                char_start: pos,
                                char_end: pos + 1,
                            });
                        }
                    }
                }
            }
            if !line.blank {
                if line.marker == b'+' {
                    let last = is_last_plus[idx];
                    spans.push(OrgSpan {
                        kind: if last {
                            SpanKind::RailBulletLast as u32
                        } else {
                            SpanKind::RailBulletBranch as u32
                        },
                        char_start: line.marker_char,
                        char_end: line.marker_char + 1,
                    });
                    active_rails.push((line.indent, !last));
                } else if line.marker != 0 {
                    active_rails.push((line.indent, false));
                }
            }
        }

        if do_inline {
            let bdir = block_directive_kind(bytes, line);
            if bdir > 0 {
                in_block = true;
                continue;
            } else if bdir < 0 {
                in_block = false;
                continue;
            }
            let ddir = is_drawer_boundary(bytes, line);
            if ddir > 0 {
                in_drawer = true;
                let mut len_c = 0u32;
                for &b in &bytes[line.first_byte..line.end] {
                    if is_utf8_lead(b) {
                        len_c += 1;
                    }
                }
                spans.push(OrgSpan {
                    kind: SpanKind::Drawer as u32,
                    char_start: line.marker_char,
                    char_end: line.marker_char + len_c,
                });
                continue;
            } else if ddir < 0 {
                in_drawer = false;
                let mut len_c = 0u32;
                for &b in &bytes[line.first_byte..line.end] {
                    if is_utf8_lead(b) {
                        len_c += 1;
                    }
                }
                spans.push(OrgSpan {
                    kind: SpanKind::Drawer as u32,
                    char_start: line.marker_char,
                    char_end: line.marker_char + len_c,
                });
                continue;
            }
            if in_drawer && !in_block && !line.blank && bytes[line.first_byte] == b':' {
                let s = &bytes[line.first_byte..line.end];
                if let Some(rel) = s[1..].iter().position(|&c| c == b':') {
                    let key_len = (rel + 2) as u32;
                    spans.push(OrgSpan {
                        kind: SpanKind::SpecialKeyword as u32,
                        char_start: line.marker_char,
                        char_end: line.marker_char + key_len,
                    });
                }
                continue;
            }
            if !in_block && !in_drawer && !line.blank {
                scan_inline_line(bytes, line, &mut spans);
            }
        }
    }

    let n = spans.len().min(out_cap);
    std::ptr::copy_nonoverlapping(spans.as_ptr(), out_ptr, n);
    n
}
