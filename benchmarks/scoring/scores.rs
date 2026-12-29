// Inputs are pre-folded ASCII filenames and a nonempty ASCII query.
fn boundary(s: &[u8], i: usize) -> bool {
    i == 0
        || matches!(
            s[i - 1],
            b' ' | b'-' | b'_' | b'.' | b'(' | b'[' | b'+' | b'/'
        )
}

fn initials(s: &[u8], q: &[u8]) -> bool {
    let mut matched = 0;
    for (i, &b) in s.iter().enumerate() {
        if b == q[matched] && boundary(s, i) {
            matched += 1;
            if matched == q.len() {
                return true;
            }
        }
    }
    false
}

fn score(s: &[u8], q: &[u8], mask: u32, starts: u32) -> i32 {
    if q.len() > s.len() {
        return -1;
    }
    let limit = s.len() - q.len();
    let start = if s[0] == q[0] {
        0
    } else {
        match s[..=limit].iter().position(|&b| b == q[0]) {
            Some(i) => i,
            None => return -1,
        }
    };
    for i in start..=limit {
        if s[i] == q[0] && (q.len() == 1 || (s[i + 1] == q[1] && s[i..].starts_with(q))) {
            if i == 0 {
                return if q.len() == s.len() { 12000 } else { 10000 };
            }
            let base = if boundary(s, i) { 8000 } else { 6000 };
            return base - i as i32;
        }
    }
    let mut pos = start + 1;
    for &byte in &q[1..] {
        let Some(offset) = s[pos..].iter().position(|&b| b == byte) else {
            return -1;
        };
        pos += offset + 1;
    }
    let gap = (pos - q.len()) as i32;
    let mut bonus = if s[0] == q[0] { 300 } else { 0 };
    if mask != 0 && (mask & starts) == mask && initials(s, q) {
        bonus += 1000;
    }
    4000 + bonus - gap
}

// SAFETY: compare.c supplies valid disjoint slices with the specified lengths.
// Only the ABI wrapper works with raw pointers.
#[no_mangle]
pub unsafe extern "C" fn rust_scores(
    rows: *const u8,
    rows_len: usize,
    meta: *const u32,
    meta_len: usize,
    term: *const u8,
    term_len: usize,
    mask: u32,
    out: *mut i32,
    out_len: usize,
) -> u64 {
    let rows = std::slice::from_raw_parts(rows, rows_len);
    let meta = std::slice::from_raw_parts(meta, meta_len);
    let q = std::slice::from_raw_parts(term, term_len);
    let out = std::slice::from_raw_parts_mut(out, out_len);
    for (i, value) in out.iter_mut().enumerate() {
        let start = meta[2 * i] as usize;
        let end = meta[2 * i + 2] as usize - 1;
        *value = score(&rows[start..end], q, mask, meta[2 * i + 1]);
    }
    out.len() as u64
}
