//! A small, dependency-free JSON reader and writer — enough for ferrixd's
//! payloads (objects of strings, numbers, booleans, `null` and arrays) and
//! for building `bot_say` / `http_request` requests.
//!
//! Parsing is lenient about what ferrixd may add later (unknown fields are
//! simply carried along), strict about syntax: a malformed payload yields
//! `None`, never a panic.
//!
//! [`Json`] is a tree of the whole text. That is the simple way, and fine for
//! most payloads. A hook call may only take so many instructions, though (five
//! million, unless the operator changes it), and the answer to an HTTP request
//! can be long: [`Reader`] goes through such a text once, and copies only what
//! you ask for.

use std::borrow::Cow;
use std::fmt::Write as _;

/// A parsed JSON value.
#[derive(Debug, Clone, PartialEq)]
pub enum Json {
    Null,
    Bool(bool),
    Number(f64),
    String(String),
    Array(Vec<Json>),
    Object(Vec<(String, Json)>),
}

static NULL: Json = Json::Null;

impl Json {
    /// Parse a complete JSON document.
    #[must_use]
    pub fn parse(text: &str) -> Option<Json> {
        let mut reader = Reader::new(text);
        let value = reader.value();
        reader.finish().then_some(value)
    }

    /// Field of an object (`Json::Null` when absent or not an object).
    #[must_use]
    pub fn get(&self, key: &str) -> &Json {
        match self {
            Json::Object(fields) => fields
                .iter()
                .find(|(k, _)| k == key)
                .map_or(&NULL, |(_, v)| v),
            _ => &NULL,
        }
    }

    /// Element of an array (`Json::Null` when out of range or not an array).
    #[must_use]
    pub fn at(&self, index: usize) -> &Json {
        match self {
            Json::Array(items) => items.get(index).unwrap_or(&NULL),
            _ => &NULL,
        }
    }

    /// String field, `""` when absent, `null` or not a string.
    #[must_use]
    pub fn str(&self, key: &str) -> &str {
        self.get(key).as_str().unwrap_or("")
    }

    /// Optional string field (`None` for absent or `null`).
    #[must_use]
    pub fn opt_str(&self, key: &str) -> Option<&str> {
        self.get(key).as_str()
    }

    #[must_use]
    pub fn as_str(&self) -> Option<&str> {
        match self {
            Json::String(s) => Some(s),
            _ => None,
        }
    }

    #[must_use]
    pub fn as_i64(&self) -> Option<i64> {
        match self {
            Json::Number(n) if n.fract() == 0.0 && n.abs() < 9.007_199_254_740_992e15 => {
                Some(*n as i64)
            }
            _ => None,
        }
    }

    #[must_use]
    pub fn as_f64(&self) -> Option<f64> {
        match self {
            Json::Number(n) => Some(*n),
            _ => None,
        }
    }

    #[must_use]
    pub fn as_bool(&self) -> Option<bool> {
        match self {
            Json::Bool(b) => Some(*b),
            _ => None,
        }
    }

    #[must_use]
    pub fn is_null(&self) -> bool {
        matches!(self, Json::Null)
    }

    /// Items of an array (empty for anything else).
    #[must_use]
    pub fn items(&self) -> &[Json] {
        match self {
            Json::Array(items) => items,
            _ => &[],
        }
    }

    /// Number of array items or object fields.
    #[must_use]
    pub fn len(&self) -> usize {
        match self {
            Json::Array(items) => items.len(),
            Json::Object(fields) => fields.len(),
            _ => 0,
        }
    }

    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }

    /// Strings of an array, skipping non-strings.
    #[must_use]
    pub fn strings(&self) -> Vec<String> {
        self.items()
            .iter()
            .filter_map(|v| v.as_str().map(str::to_owned))
            .collect()
    }

    /// Serialize back to JSON text.
    #[must_use]
    pub fn to_json(&self) -> String {
        let mut out = String::new();
        self.write(&mut out);
        out
    }

    fn write(&self, out: &mut String) {
        match self {
            Json::Null => out.push_str("null"),
            Json::Bool(b) => out.push_str(if *b { "true" } else { "false" }),
            Json::Number(n) if n.is_finite() => {
                if n.fract() == 0.0 && n.abs() < 1e15 {
                    let _ = write!(out, "{}", *n as i64);
                } else {
                    let _ = write!(out, "{n}");
                }
            }
            Json::Number(_) => out.push_str("null"),
            Json::String(s) => push_string(out, s),
            Json::Array(items) => {
                out.push('[');
                for (i, item) in items.iter().enumerate() {
                    if i > 0 {
                        out.push(',');
                    }
                    item.write(out);
                }
                out.push(']');
            }
            Json::Object(fields) => {
                out.push('{');
                for (i, (k, v)) in fields.iter().enumerate() {
                    if i > 0 {
                        out.push(',');
                    }
                    push_string(out, k);
                    out.push(':');
                    v.write(out);
                }
                out.push('}');
            }
        }
    }
}

impl From<&str> for Json {
    fn from(s: &str) -> Self {
        Json::String(s.to_owned())
    }
}
impl From<String> for Json {
    fn from(s: String) -> Self {
        Json::String(s)
    }
}
impl From<bool> for Json {
    fn from(b: bool) -> Self {
        Json::Bool(b)
    }
}
impl From<i64> for Json {
    fn from(n: i64) -> Self {
        Json::Number(n as f64)
    }
}
impl<T: Into<Json>> From<Option<T>> for Json {
    fn from(v: Option<T>) -> Self {
        v.map_or(Json::Null, Into::into)
    }
}

/// How many bytes come before the first that `special` wants. wasmi charges
/// fuel for every step, so what is not in the way is passed over in a loop
/// that does nothing else.
fn run(text: &str, special: impl Fn(u8) -> bool) -> usize {
    text.bytes().position(special).unwrap_or(text.len())
}

/// Append `s` to `out` as a quoted JSON string.
pub fn push_string(out: &mut String, s: &str) {
    out.reserve(s.len() + 2);
    out.push('"');
    let mut rest = s;
    loop {
        let plain = run(rest, |b| b < 0x20 || b == b'"' || b == b'\\');
        out.push_str(&rest[..plain]);
        let Some(byte) = rest.as_bytes().get(plain) else {
            break;
        };
        match byte {
            b'"' => out.push_str("\\\""),
            b'\\' => out.push_str("\\\\"),
            b'\n' => out.push_str("\\n"),
            b'\r' => out.push_str("\\r"),
            b'\t' => out.push_str("\\t"),
            _ => {
                let _ = write!(out, "\\u{byte:04x}");
            }
        }
        rest = &rest[plain + 1..];
    }
    out.push('"');
}

/// `s` as a quoted JSON string.
#[must_use]
pub fn quote(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    push_string(&mut out, s);
    out
}

/// Build a JSON object: `json::object([("target", "#x".into()), ("text", text.into())])`.
#[must_use]
pub fn object<const N: usize>(fields: [(&str, Json); N]) -> Json {
    Json::Object(fields.into_iter().map(|(k, v)| (k.to_owned(), v)).collect())
}

/// Reads a JSON text piece by piece, with few instructions and few copies.
///
/// Each method takes one value. One of another type is passed over and counts
/// as empty (`""`, 0, `false`, no fields, no items). After an error in the
/// text, everything is empty; [`finish`](Reader::finish) tells.
///
/// ```
/// use ferrixd_plugin::json::Reader;
///
/// let mut names = Vec::new();
/// let mut reader = Reader::new(r#"{"next": 3, "users": [{"name": "ada", "age": 36}]}"#);
/// reader.object(|key, r| match key {
///     "users" => r.array(|r| {
///         r.object(|key, r| match key {
///             "name" => names.push(r.string().into_owned()),
///             _ => r.skip(),
///         });
///     }),
///     _ => r.skip(),
/// });
/// assert!(reader.finish());
/// assert_eq!(names, ["ada"]);
/// ```
#[derive(Debug, Clone)]
pub struct Reader<'a> {
    rest: &'a str,
    failed: bool,
    escapes_left: usize,
}

impl<'a> Reader<'a> {
    #[must_use]
    pub fn new(text: &'a str) -> Self {
        Reader {
            rest: text,
            failed: false,
            escapes_left: usize::MAX,
        }
    }

    /// Fail when the strings that are read (not those that are skipped) have
    /// more than `count` escapes such as `\n` in total. Each takes as many
    /// instructions as dozens of other characters, so a text from outside
    /// could use up what a hook call has.
    #[must_use]
    pub fn max_escapes(mut self, count: usize) -> Self {
        self.escapes_left = count;
        self
    }

    /// Whether there was no error so far.
    #[must_use]
    pub fn is_ok(&self) -> bool {
        !self.failed
    }

    /// Whether there was no error, and nothing is left.
    #[must_use]
    pub fn finish(mut self) -> bool {
        self.peek();
        !self.failed && self.rest.is_empty()
    }

    fn fail(&mut self) {
        self.failed = true;
        self.rest = "";
    }

    /// The next byte that is no space; 0 at the end.
    fn peek(&mut self) -> u8 {
        loop {
            match self.rest.as_bytes().first() {
                Some(b' ' | b'\t' | b'\n' | b'\r') => self.rest = &self.rest[1..],
                other => return other.copied().unwrap_or(0),
            }
        }
    }

    /// Go past `byte` (not 0), if it is next.
    fn eat(&mut self, byte: u8) -> bool {
        let there = self.peek() == byte;
        if there {
            self.rest = &self.rest[1..];
        }
        there
    }

    /// Call `field` with each key of an object. It has to take the value, or
    /// to [`skip`](Reader::skip) it.
    pub fn object(&mut self, mut field: impl FnMut(&str, &mut Self)) {
        if !self.eat(b'{') {
            return self.skip();
        }
        if self.eat(b'}') {
            return;
        }
        loop {
            if !self.eat(b'"') {
                return self.fail();
            }
            let key = self.string_after_quote();
            if !self.eat(b':') {
                return self.fail();
            }
            field(&key, self);
            if self.eat(b'}') {
                return;
            }
            if !self.eat(b',') {
                return self.fail();
            }
        }
    }

    /// Call `item` for each value of an array. It has to take it, or to
    /// [`skip`](Reader::skip) it.
    pub fn array(&mut self, mut item: impl FnMut(&mut Self)) {
        if !self.eat(b'[') {
            return self.skip();
        }
        if self.eat(b']') {
            return;
        }
        loop {
            item(self);
            if self.eat(b']') {
                return;
            }
            if !self.eat(b',') {
                return self.fail();
            }
        }
    }

    /// A string. Without escapes, it is not copied.
    pub fn string(&mut self) -> Cow<'a, str> {
        if self.eat(b'"') {
            return self.string_after_quote();
        }
        self.skip();
        Cow::Borrowed("")
    }

    /// A whole number (0 for one with a fraction).
    pub fn integer(&mut self) -> i64 {
        match self.peek() {
            b'-' | b'0'..=b'9' => {
                let token = self.token();
                match token.parse() {
                    Ok(number) => number,
                    Err(_) => self.float(token).as_i64().unwrap_or(0),
                }
            }
            _ => {
                self.skip();
                0
            }
        }
    }

    pub fn boolean(&mut self) -> bool {
        self.peek();
        let yes = self.rest.starts_with("true");
        self.skip();
        yes
    }

    /// Any value, with all that is in it (at most 64 levels).
    pub fn value(&mut self) -> Json {
        self.value_at(0)
    }

    fn value_at(&mut self, depth: u32) -> Json {
        match self.peek() {
            b'"' => Json::String(self.string().into_owned()),
            b'{' if depth < 64 => {
                let mut fields = Vec::new();
                self.object(|key, r| fields.push((key.to_owned(), r.value_at(depth + 1))));
                Json::Object(fields)
            }
            b'[' if depth < 64 => {
                let mut items = Vec::new();
                self.array(|r| items.push(r.value_at(depth + 1)));
                Json::Array(items)
            }
            b'-' | b'0'..=b'9' => {
                let token = self.token();
                self.float(token)
            }
            _ => self.word(),
        }
    }

    /// Go past a value of any type. What is in it is not checked closely.
    pub fn skip(&mut self) {
        let mut depth = 0u32;
        loop {
            match self.peek() {
                b'"' => {
                    self.rest = &self.rest[1..];
                    self.skip_string();
                }
                b'{' | b'[' => {
                    depth += 1;
                    self.rest = &self.rest[1..];
                }
                b'}' | b']' if depth > 0 => {
                    depth -= 1;
                    self.rest = &self.rest[1..];
                }
                b',' | b':' if depth > 0 => {
                    self.rest = &self.rest[1..];
                    continue;
                }
                b'-' | b'0'..=b'9' => {
                    self.token();
                }
                _ => {
                    self.word();
                }
            }
            if depth == 0 || self.failed {
                return;
            }
        }
    }

    fn skip_string(&mut self) {
        loop {
            let plain = run(self.rest, |b| b == b'"' || b == b'\\');
            let rest = &self.rest[plain..];
            if let Some(rest) = rest.strip_prefix('"') {
                self.rest = rest;
                return;
            }
            // What is behind a backslash can be a quote.
            match rest.get(2..) {
                Some(rest) => self.rest = rest,
                None => return self.fail(),
            }
        }
    }

    /// `true`, `false` or `null`.
    fn word(&mut self) -> Json {
        for (word, value) in [
            ("true", Json::Bool(true)),
            ("false", Json::Bool(false)),
            ("null", Json::Null),
        ] {
            if let Some(rest) = self.rest.strip_prefix(word) {
                self.rest = rest;
                return value;
            }
        }
        self.fail();
        Json::Null
    }

    /// The characters of a number.
    fn token(&mut self) -> &'a str {
        let end = run(self.rest, |b| {
            !matches!(b, b'-' | b'+' | b'.' | b'e' | b'E' | b'0'..=b'9')
        });
        let (token, rest) = self.rest.split_at(end);
        self.rest = rest;
        token
    }

    fn float(&mut self, token: &str) -> Json {
        if let Ok(number) = token.parse() {
            return Json::Number(number);
        }
        self.fail();
        Json::Null
    }

    /// The rest of a string, behind its first quote.
    fn string_after_quote(&mut self) -> Cow<'a, str> {
        let text = self.rest;
        let special = |b: u8| b == b'"' || b == b'\\';
        let end = run(text, special);
        if text.as_bytes().get(end) == Some(&b'"') {
            self.rest = &text[end + 1..];
            return Cow::Borrowed(&text[..end]);
        }
        // Not for all of `text`: that is the rest of the document, and there can
        // be many strings in it.
        let mut out = String::with_capacity(end + 16);
        // From `start` on, nothing is copied yet; from `at` on, nothing seen.
        let (mut start, mut at) = (0, 0);
        loop {
            at += run(&text[at..], special);
            if start < at {
                out.push_str(&text[start..at]);
            }
            let Some(&code) = text.as_bytes().get(at + 1) else {
                // The last byte: the end of the string, or half of an escape.
                if text.as_bytes().get(at) == Some(&b'"') {
                    self.rest = "";
                    return Cow::Owned(out);
                }
                break;
            };
            if text.as_bytes()[at] == b'"' {
                self.rest = &text[at + 1..];
                return Cow::Owned(out);
            }
            if self.escapes_left == 0 {
                break;
            }
            self.escapes_left -= 1;
            start = at + 2;
            match code {
                // It stands for itself: copied with what follows.
                b'"' | b'\\' => start = at + 1,
                b'n' => out.push('\n'),
                _ if code.is_ascii() => {
                    self.rest = &text[start..];
                    let Some(c) = self.escape(code) else { break };
                    out.push(c);
                    start = text.len() - self.rest.len();
                    at = start;
                    continue;
                }
                _ => break,
            }
            at += 2;
        }
        self.fail();
        Cow::Borrowed("")
    }

    /// The escapes that are less common, in a function of their own: what is
    /// in the loop above costs fuel even when it is not used.
    #[inline(never)]
    fn escape(&mut self, code: u8) -> Option<char> {
        match code {
            b't' => Some('\t'),
            b'r' => Some('\r'),
            b'b' => Some('\u{8}'),
            b'f' => Some('\u{c}'),
            b'/' => Some('/'),
            b'u' => self.unicode(),
            _ => None,
        }
    }

    fn unicode(&mut self) -> Option<char> {
        let first = self.hex4()?;
        let mut code = first;
        if (0xD800..0xDC00).contains(&first) {
            if let Some(rest) = self.rest.strip_prefix("\\u") {
                self.rest = rest;
                self.escapes_left = self.escapes_left.checked_sub(1)?;
                let low = self.hex4().filter(|c| (0xDC00..0xE000).contains(c))?;
                code = 0x10000 + ((first - 0xD800) << 10) + (low - 0xDC00);
            }
        }
        Some(char::from_u32(code).unwrap_or('\u{fffd}'))
    }

    fn hex4(&mut self) -> Option<u32> {
        let (digits, rest) = (self.rest.get(..4)?, self.rest.get(4..)?);
        self.rest = rest;
        let mut code = 0;
        for byte in digits.bytes() {
            // Not `from_str_radix`: it takes more fuel, and a sign.
            let digit = match byte {
                b'0'..=b'9' => byte - b'0',
                b'a'..=b'f' => byte - b'a' + 10,
                b'A'..=b'F' => byte - b'A' + 10,
                _ => return None,
            };
            code = code * 16 + u32::from(digit);
        }
        Some(code)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_payloads() {
        let v = Json::parse(
            r#"{"a":"x\"y\u00fc\ud83d\ude00","n":null,"b":true,"i":-12,"arr":[1,"two",{"k":[]}]}"#,
        )
        .unwrap();
        assert_eq!(v.str("a"), "x\"y\u{fc}\u{1f600}");
        assert!(v.get("n").is_null());
        assert!(v.opt_str("n").is_none());
        assert_eq!(v.get("b").as_bool(), Some(true));
        assert_eq!(v.get("i").as_i64(), Some(-12));
        assert_eq!(v.get("arr").at(1).as_str(), Some("two"));
        assert_eq!(v.get("missing").at(3), &Json::Null);
    }

    #[test]
    fn rejects_garbage() {
        for bad in [
            "",
            "{",
            r#"{"a"}"#,
            r#"{"a":1,}"#,
            "[1 2]",
            r#""\x""#,
            "nul",
            "{} x",
            "[1,]",
            "[1}",
            "-",
            "1.2.3",
            r#""\"#,
            r#""\u12"#,
            r#""\u+123""#,
            r#""\ud83d\u0041""#,
            r#""\ü""#,
            "\0",
        ] {
            assert!(Json::parse(bad).is_none(), "{bad}");
            // `skip` lets some of these through, but it has to come to an end.
            Reader::new(bad).skip();
            let mut reader = Reader::new(bad);
            reader.object(|_, r| r.array(|r| r.object(|_, r| r.skip())));
        }
    }

    #[test]
    fn a_reader_stops_at_an_error() {
        for bad in [
            "",
            "{",
            r#"{"a"}"#,
            r#"{"a":1,}"#,
            r#"{"a":"\x"}"#,
            "{a:1}",
            r#"{"a":"b"#,
        ] {
            let mut reader = Reader::new(bad);
            reader.object(|_, r| drop(r.string()));
            assert!(!reader.is_ok(), "{bad}");
            assert_eq!((reader.string(), reader.integer()), ("".into(), 0));
        }
    }

    #[test]
    fn nesting_has_a_limit() {
        let nested = |n| "[".repeat(n) + &"]".repeat(n);
        assert!(Json::parse(&nested(64)).is_some());
        assert!(Json::parse(&nested(65)).is_none());
        let deep = nested(100_000);
        let mut reader = Reader::new(&deep);
        reader.skip();
        assert!(reader.finish());
    }

    #[test]
    fn strings() {
        for text in [
            "",
            "a",
            "\"ü\\\n\r\t\u{1}\u{8}\u{c}é\"",
            "\\u0041",
            "😀/\u{7f}",
        ] {
            assert_eq!(Json::parse(&quote(text)), Some(text.into()));
        }
        assert_eq!(quote("\u{1f}\u{7f}\r\té"), "\"\\u001f\u{7f}\\r\\té\"");
        // Half of a pair is not an error, as before.
        assert_eq!(
            Json::parse(r#""\ud83d!\udc00\/\b\f""#),
            Some("\u{fffd}!\u{fffd}/\u{8}\u{c}".into())
        );
    }

    #[test]
    fn a_reader_takes_what_it_is_asked_for() {
        let text = r#" { "a" : [1, -2.5e+3, "x", {"b": null}], "s\u0061": "\"}",
            "n": -12, "f": 1.5, "e": 2e3, "big": 9007199254740993, "t": true, "no": "true",
            "o": {"k": [true, false]}, "plain": "end" } "#;
        let mut found = Vec::new();
        let mut reader = Reader::new(text);
        reader.object(|key, r| match key {
            "n" | "f" | "e" | "big" => found.push(format!("{key}={}", r.integer())),
            "t" | "no" => found.push(format!("{key}={}", r.boolean())),
            "o" => found.push(format!("{key}={}", r.value().to_json())),
            "plain" => assert!(matches!(r.string(), Cow::Borrowed("end"))),
            "sa" => found.push(format!("{key}={}", r.string())),
            _ => r.skip(),
        });
        assert!(reader.finish());
        assert_eq!(
            found,
            [
                "sa=\"}",
                "n=-12",
                "f=0",
                "e=2000",
                "big=9007199254740993",
                "t=true",
                "no=false",
                r#"o={"k":[true,false]}"#
            ]
        );

        // Another type is as good as nothing, and the next value is right.
        let mut reader = Reader::new(r#"[{"a": 1}, "x", [2], 3]"#);
        let mut seen = 0;
        reader.array(|r| {
            seen += 1;
            match seen {
                1 => assert_eq!(r.string(), ""),
                2 => r.object(|_, _| unreachable!()),
                3 => assert_eq!(r.integer(), 0),
                _ => assert_eq!(r.integer(), 3),
            }
        });
        assert!(reader.finish());
        assert_eq!(seen, 4);
    }

    #[test]
    fn escapes_can_be_limited() {
        let text = r#"["\n\u0041", "\"\\"]"#;
        // Two escapes for one character.
        let pair = r#"["\ud83d\ude00"]"#;
        for (text, max, ok) in [
            (text, 3, false),
            (text, 4, true),
            (pair, 1, false),
            (pair, 2, true),
        ] {
            let mut reader = Reader::new(text).max_escapes(max);
            reader.array(|r| drop(r.string()));
            assert_eq!(reader.finish(), ok, "{text} with {max}");
        }
        let mut reader = Reader::new(text).max_escapes(0);
        reader.skip();
        assert!(reader.finish());
    }

    #[test]
    fn short_strings_take_little_memory() {
        let text = format!("[{}0]", r#""a\n","#.repeat(5000));
        let Some(Json::Array(items)) = Json::parse(&text) else {
            panic!("not an array");
        };
        for item in &items[..5000] {
            let Json::String(item) = item else {
                panic!("not a string");
            };
            assert_eq!(item, "a\n");
            assert!(item.capacity() <= 64, "{}", item.capacity());
        }
    }

    #[test]
    fn round_trips() {
        let o = object([
            ("t", "a\"b\n\u{1}".into()),
            ("r", Json::Null),
            ("n", 5i64.into()),
        ]);
        assert_eq!(o.to_json(), r#"{"t":"a\"b\n\u0001","r":null,"n":5}"#);
        assert_eq!(Json::parse(&o.to_json()).unwrap(), o);
    }
}
