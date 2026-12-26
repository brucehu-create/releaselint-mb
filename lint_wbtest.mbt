///|
test "the key does not alter leading spaces, Unicode, source lines or separators" {
  let result = analyze("\r\n 文档\\A.TXT. \r\n 文档/a.txt\n")
  assert_eq(result.entries.length(), 2)
  assert_eq(result.entries[0].path, " 文档\\A.TXT. ")
  assert_eq(result.entries[0].key, Some(" 文档/a.txt"))
  assert_eq(result.findings[0].line, 2)
  assert_eq(result.findings[0].component, 2)
  assert_eq(result.findings[1].line, 3)
  assert_eq(result.findings[1].related_line, Some(2))
}

///|
test "the policy deliberately does not fold or normalize non-ASCII letters" {
  let result = analyze("résumé\nRÉSUMÉ\nre\u{301}sume\u{301}\n東京/🧭")
  assert_eq(result.findings.length(), 0)
  assert_eq(result.entries[3].key, Some("東京/🧭"))
}

///|
test "device stems include extensions, superscripts and spaces before a dot" {
  for
    stem in [
      "con", "PRN", "Aux", "NuL", "com1", "COM9", "lpt1", "LPT9", "Com¹", "lpt²",
      "LPT³",
    ] {
    let result = analyze("src/" + stem + " .txt.bak/readme")
    assert_eq(result.findings.length(), 1)
    assert_eq(result.findings[0].code, "DEVICE")
    assert_eq(result.findings[0].component, 2)
  }
}

///|
test "near misses are valid file names" {
  let result = analyze(
    "com0\nCOM10.txt\nCOM⁴\nlpt0\nLPT10\nauxiliary\n.nul\nconifer\n_prn\nlog\nlogger/info",
  )
  assert_eq(result.findings.length(), 0)
}

///|
test "all C0 values except the LF delimiter are forbidden, including lone CR" {
  for number in 0..<32 {
    if number == 10 {
      continue
    }
    let name = StringBuilder()
    name.write_string("folder/a")
    name.write_char(number.unsafe_to_char())
    let report = analyze(name.to_string())
    assert_eq(report.findings.length(), 1)
    assert_eq(report.findings[0].code, "FORBIDDEN")
    assert_eq(report.findings[0].component, 2)
  }
}

///|
test "disallowed punctuation is checked per component" {
  for marker in ["<", ">", ":", "\"", "|", "?", "*"] {
    let result = analyze("assets/image" + marker + ".png")
    assert_eq(result.findings[0].code, "FORBIDDEN")
    assert_eq(result.findings[0].component, 2)
  }
}

///|
test "invalid path structures never alias a relative path" {
  let result = analyze(
    "file\n/file\n\\\\host\\file\nZ:file\n./file\n../file\nfile/\nfile//x\n.../file",
  )
  assert_eq(result.findings.length(), 8)
  assert_eq(result.entries[0].key, Some("file"))
  for index in 1..<result.entries.length() {
    assert_eq(result.entries[index].key, None)
  }
}

///|
test "a rejected root does not conceal a bad name in the remaining path" {
  let result = analyze(
    "/img/NUL.txt\nC:\\out\\bad?.txt\n\\\\host\\share\\AUX\n/",
  )
  assert_eq(result.findings.length(), 7)
  assert_eq(result.findings[0].code, "ROOTED")
  assert_eq(result.findings[1].code, "DEVICE")
  assert_eq(result.findings[1].component, 2)
  assert_eq(result.findings[2].code, "DRIVE")
  assert_eq(result.findings[3].code, "FORBIDDEN")
  assert_eq(result.findings[3].component, 2)
  assert_eq(result.findings[5].component, 3)
  for entry in result.entries {
    assert_eq(entry.key, None)
  }
}

///|
test "an alias followed by an exact duplicate refers to that exact spelling" {
  let result = analyze("Test\nTEST\nTEST\nTest")
  assert_eq(result.findings.length(), 3)
  assert_eq(result.findings[0].code, "COLLISION")
  assert_eq(result.findings[1].code, "DUPLICATE")
  assert_eq(result.findings[1].related_line, Some(2))
  assert_eq(result.findings[2].related_line, Some(1))
}

///|
test "every strict file prefix is linked even when parents occur later" {
  let result = analyze("root/sub/note\nROOT/SUB\nRoot")
  assert_eq(result.findings.length(), 3)
  assert_eq(result.findings[0].related_line, Some(3))
  assert_eq(result.findings[0].component, 1)
  assert_eq(result.findings[1].related_line, Some(2))
  assert_eq(result.findings[1].component, 2)
  assert_eq(result.findings[2].line, 2)
  assert_eq(result.findings[2].related_line, Some(3))
}

///|
test "trailing dots and spaces on a directory can expose a file conflict" {
  let result = analyze("photos\nPHOTOS .\\a.jpg")
  assert_eq(result.findings.length(), 2)
  assert_eq(result.findings[0].code, "TRAILING")
  assert_eq(result.findings[1].code, "FILE_PARENT")
  assert_eq(result.findings[1].related_line, Some(1))
}

///|
test "a reserved stem, a trailing dot and a collision can coexist" {
  let result = analyze("nul\nNuL.")
  assert_eq(result.findings.length(), 4)
  assert_eq(result.findings[0].code, "DEVICE")
  assert_eq(result.findings[1].code, "TRAILING")
  assert_eq(result.findings[2].code, "DEVICE")
  assert_eq(result.findings[3].code, "COLLISION")
}

///|
test "many distinct siblings plus one deliberate alias" {
  let paths = StringBuilder()
  for index in 0..<2000 {
    paths.write_string("dist/file-\{index}.js\n")
  }
  paths.write_string("DIST/file-123.JS")
  let result = analyze(paths.to_string())
  assert_eq(result.entries.length(), 2001)
  assert_eq(result.findings.length(), 1)
  assert_eq(result.findings[0].related_line, Some(124))
}
