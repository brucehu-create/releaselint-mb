///|
priv struct Entry {
  line : Int32
  path : String
  key : String?
}

///|
priv struct Finding {
  line : Int32
  component : Int32
  related_line : Int32?
  code : String
  message : String
  suggestion : String
}

///|
/// Keep both nullable keys present in every record across compiler versions.
impl ToJson for Entry with fn to_json(self) {
  let key : Json = match self.key {
    Some(value) => Json::string(value)
    None => Json::null()
  }
  { "line": self.line, "path": self.path, "key": key }
}

///|
impl ToJson for Finding with fn to_json(self) {
  let related : Json = match self.related_line {
    Some(value) => @json.to_json(value)
    None => Json::null()
  }
  {
    "line": self.line,
    "component": self.component,
    "related_line": related,
    "code": self.code,
    "message": self.message,
    "suggestion": self.suggestion,
  }
}

///|
#derive(ToJson)
priv struct Report {
  entries : Array[Entry]
  findings : Array[Finding]
}

///|
fn ascii_fold(name : String) -> String {
  let folded = StringBuilder()
  for ch in name {
    folded.write_char(ch.to_ascii_lowercase())
  }
  folded.to_string()
}

///|
/// Check the device stem before the first extension, including DOS aliases
/// with superscript digits. The input is already folded to ASCII lowercase.
fn is_device(name : String) -> Bool {
  let stem = match name.split_once(".") {
    Some((first, _)) => first.trim_end(chars=" ").to_owned()
    None => name
  }
  match stem {
    "con" | "prn" | "aux" | "nul" => true
    _ =>
      match stem.to_array() {
        ['c', 'o', 'm', digit] | ['l', 'p', 't', digit] =>
          "123456789¹²³".contains_char(digit)
        _ => false
      }
  }
}

///|
fn forbidden(name : String) -> Bool {
  for ch in name {
    if ch.to_int() < 32 || "<>:\"|?*".contains_char(ch) {
      return true
    }
  }
  false
}

///|
/// Never turn a rooted path, a traversal or a missing component into a
/// relative path. Keep usable comparison keys even for unsafe spellings.
fn check_path(
  path : String,
  line : Int32,
  findings : Array[Finding],
) -> String? {
  fn warn(
    component : Int32,
    code : String,
    message : String,
    suggestion : String,
  ) -> Unit {
    findings.push({
      line,
      component,
      related_line: None,
      code,
      message,
      suggestion,
    })
  }
  let portable = path.replace_all(old="\\", new="/")
  // Exclude the root marker from component numbering, but still diagnose
  // bad names in the remainder. A rejected root never receives a key.
  let mut comparable = true
  let remainder = if portable.has_prefix("/") {
    warn(
      0, "ROOTED", "Rooted or UNC path", "List a path relative to the package root.",
    )
    comparable = false
    portable.trim_start(chars="/").to_owned()
  } else {
    match portable.to_array() {
      [letter, ':', ..] if letter.is_ascii_alphabetic() => {
        warn(
          0, "DRIVE", "Drive-qualified path", "Replace the drive path with a package-relative path.",
        )
        comparable = false
        let (_, rest) = portable.split_at(2)
        rest.trim_start(chars="/").to_owned()
      }
      _ => portable
    }
  }
  if remainder == "" {
    return None
  }
  let parts : Array[String] = []
  for index, view in remainder.split("/").to_array() {
    let position = index + 1
    let name = view.to_owned()
    if name == "" {
      warn(
        position, "EMPTY_COMPONENT", "Empty component", "Use one separator between names and end with a file name.",
      )
      comparable = false
      continue
    }
    if name == "." || name == ".." {
      warn(
        position, "DOT_SEGMENT", "Dot segment", "List the intended file directly under the package root or a named folder.",
      )
      comparable = false
      continue
    }
    if forbidden(name) {
      warn(
        position, "FORBIDDEN", "Disallowed character or control code", "Replace forbidden characters with underscores.",
      )
    }
    let trimmed = name.trim_end(chars=" .").to_owned()
    if trimmed != name {
      warn(
        position, "TRAILING", "Trailing dot or space", "Choose a nonempty name without final dots or spaces and recheck for collisions.",
      )
    }
    if trimmed == "" {
      comparable = false
      continue
    }
    let folded = ascii_fold(trimmed)
    if is_device(folded) {
      warn(
        position, "DEVICE", "Reserved Windows device name", "Prefix the name with an underscore before any extension.",
      )
    }
    parts.push(folded)
  }
  if comparable {
    Some(parts.join("/"))
  } else {
    None
  }
}

///|
/// Each node represents a complete component, so "log" cannot match "logger".
priv struct PathNode {
  children : Map[String, PathNode]
  mut file : Int32?
}

///|
fn empty_node() -> PathNode {
  { children: Map([]), file: None, }
}

///|
fn analyze(manifest : String) -> Report {
  let entries : Array[Entry] = []
  let findings : Array[Finding] = []
  let spellings : Map[String, Int32] = Map([])
  let root = empty_node()
  let lines = manifest.split("\n").to_array()
  for index, raw in lines {
    let content = if index + 1 < lines.length() {
      raw.strip_suffix("\r").unwrap_or(raw)
    } else {
      raw
    }
    if content.is_empty() {
      continue
    }
    let line = index + 1
    let path = content.to_owned()
    let key = check_path(path, line, findings)
    entries.push({ line, path, key, })
    let duplicate = spellings.get(path)
    match duplicate {
      Some(first) =>
        findings.push({
          line,
          component: 0,
          related_line: Some(first),
          code: "DUPLICATE",
          message: "Repeated manifest entry",
          suggestion: "Keep one copy of this path.",
        })
      None => spellings.set(path, line)
    }
    guard key is Some(canonical) else { continue }
    let mut node = root
    for segment in canonical.split("/") {
      node = node.children.get_or_init(segment.to_owned(), empty_node)
    }
    match node.file {
      None => node.file = Some(line)
      Some(first) if duplicate is None =>
        findings.push({
          line,
          component: 0,
          related_line: Some(first),
          code: "COLLISION",
          message: "Different spellings share a comparison key",
          suggestion: "Rename one entry with a distinct stem, such as a -v2 suffix before the extension.",
        })
      _ => ()
    }
  }
  // Wait until every file is indexed, so a later parent is also detected.
  for entry in entries {
    guard entry.key is Some(key) else { continue }
    let mut node = root
    let mut depth = 0
    for segment in key.split("/") {
      if node.file is Some(parent) {
        findings.push({
          line: entry.line,
          component: depth,
          related_line: Some(parent),
          code: "FILE_PARENT",
          message: "A file is also required as a directory",
          suggestion: "Rename the file or use a distinct directory name, such as a -files suffix.",
        })
      }
      node = node.children[segment.to_owned()]
      depth += 1
    }
  }
  { entries, findings, }
}

///|
/// Inspect a decoded file list. This pure entry point never opens a path.
#export_name("lint")
pub fn lint(manifest : String) -> String {
  @json.to_json(analyze(manifest)).stringify()
}
