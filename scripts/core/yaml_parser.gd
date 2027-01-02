class_name MiniYamlParser
extends RefCounted


static func parse(text: String) -> Variant:
  var raw_lines := text.replace("\r\n", "\n").split("\n")
  var lines: Array[Dictionary] = []
  for raw in raw_lines:
    var expanded := _expand_leading_tabs(raw)
    var stripped := expanded.strip_edges(false, true)
    var trimmed := stripped.strip_edges()
    if trimmed.is_empty() or trimmed.begins_with("#"):
      lines.append({ "indent": -1, "text": "", "raw": expanded })
    else:
      var indent := _count_leading_spaces(expanded)
      lines.append({ "indent": indent, "text": stripped.substr(indent), "raw": expanded })

  var idx := _next_content_line(lines, 0)
  if idx >= lines.size():
    return {}
  var res := _parse_node(lines, idx, int(lines[idx]["indent"]))
  return res["value"]


static func _expand_leading_tabs(line: String) -> String:
  var i := 0
  var out := ""
  while i < line.length():
    var ch := line[i]
    if ch == "\t":
      out += "  "
    elif ch == " ":
      out += " "
    else:
      return out + line.substr(i)
    i += 1
  return out


static func _count_leading_spaces(line: String) -> int:
  var count := 0
  while count < line.length() and line[count] == " ":
    count += 1
  return count


static func _next_content_line(lines: Array[Dictionary], start_idx: int) -> int:
  var idx := start_idx
  while idx < lines.size():
    if int(lines[idx]["indent"]) >= 0:
      return idx
    idx += 1
  return lines.size()


static func _parse_node(lines: Array[Dictionary], idx: int, expected_indent: int) -> Dictionary:
  idx = _next_content_line(lines, idx)
  if idx >= lines.size():
    return { "value": null, "next_idx": idx }
  var line_text: String = lines[idx]["text"]
  if line_text == "-" or line_text.begins_with("- "):
    return _parse_list(lines, idx, expected_indent)
  return _parse_map(lines, idx, expected_indent)


static func _parse_list(lines: Array[Dictionary], idx: int, list_indent: int) -> Dictionary:
  var result: Array = []
  while idx < lines.size():
    idx = _next_content_line(lines, idx)
    if idx >= lines.size():
      break
    var indent: int = lines[idx]["indent"]
    var text: String = lines[idx]["text"]
    if indent != list_indent:
      break
    if not (text == "-" or text.begins_with("- ")):
      break

    var item_offset := 1
    while item_offset < text.length() and text[item_offset] == " ":
      item_offset += 1
    var rest := text.substr(item_offset)
    var content_indent := list_indent + item_offset

    if rest.is_empty():
      var next_idx := _next_content_line(lines, idx + 1)
      if next_idx < lines.size() and int(lines[next_idx]["indent"]) > list_indent:
        var child := _parse_node(lines, next_idx, int(lines[next_idx]["indent"]))
        result.append(child["value"])
        idx = child["next_idx"]
      else:
        result.append(null)
        idx += 1
      continue

    var colon_pos := _find_mapping_colon(rest)
    if colon_pos >= 0:
      # Inline start of a mapping inside a list item, e.g. "- name: Has powerup"
      var item_map: Dictionary = {}
      var entry_res := _parse_map_entry(lines, idx, content_indent, rest, colon_pos)
      item_map[entry_res["key"]] = entry_res["value"]
      idx = entry_res["next_idx"]

      while idx < lines.size():
        var next_i := _next_content_line(lines, idx)
        if next_i >= lines.size():
          idx = next_i
          break
        var next_indent: int = lines[next_i]["indent"]
        if next_indent < content_indent:
          idx = next_i
          break
        if next_indent > content_indent:
          break
        var next_text: String = lines[next_i]["text"]
        var next_colon := _find_mapping_colon(next_text)
        if next_colon < 0:
          break
        var more := _parse_map_entry(lines, next_i, content_indent, next_text, next_colon)
        item_map[more["key"]] = more["value"]
        idx = more["next_idx"]
      result.append(item_map)
    else:
      result.append(_parse_scalar(rest))
      idx += 1

  return { "value": result, "next_idx": idx }


static func _parse_map(lines: Array[Dictionary], idx: int, map_indent: int) -> Dictionary:
  var result: Dictionary = {}
  while idx < lines.size():
    idx = _next_content_line(lines, idx)
    if idx >= lines.size():
      break
    var indent: int = lines[idx]["indent"]
    if indent != map_indent:
      break
    var text: String = lines[idx]["text"]
    if text == "-" or text.begins_with("- "):
      break
    var colon_pos := _find_mapping_colon(text)
    if colon_pos < 0:
      idx += 1
      continue
    var entry := _parse_map_entry(lines, idx, map_indent, text, colon_pos)
    result[entry["key"]] = entry["value"]
    idx = entry["next_idx"]
  return { "value": result, "next_idx": idx }


static func _parse_map_entry(
    lines: Array[Dictionary],
    idx: int,
    entry_indent: int,
    text: String,
    colon_pos: int
) -> Dictionary:
  var key := _unquote(text.substr(0, colon_pos).strip_edges())
  var val_part := text.substr(colon_pos + 1).strip_edges()

  if val_part == "|" or val_part == "|-" or val_part == "|+":
    var block := _parse_block_scalar(lines, idx + 1, entry_indent, val_part)
    return { "key": key, "value": block["value"], "next_idx": block["next_idx"] }

  var cleaned_val := _strip_inline_comment(val_part).strip_edges()
  if cleaned_val.is_empty():
    var next_i := _next_content_line(lines, idx + 1)
    if next_i < lines.size() and int(lines[next_i]["indent"]) > entry_indent:
      var child := _parse_node(lines, next_i, int(lines[next_i]["indent"]))
      return { "key": key, "value": child["value"], "next_idx": child["next_idx"] }
    return { "key": key, "value": null, "next_idx": idx + 1 }

  if cleaned_val.begins_with("[") and cleaned_val.ends_with("]"):
    return { "key": key, "value": _parse_inline_list(cleaned_val), "next_idx": idx + 1 }

  return { "key": key, "value": _parse_scalar(val_part), "next_idx": idx + 1 }


static func _parse_block_scalar(
    lines: Array[Dictionary],
    start_idx: int,
    parent_indent: int,
    indicator: String
) -> Dictionary:
  var block_lines: PackedStringArray = []
  var block_indent := -1
  var idx := start_idx

  while idx < lines.size():
    var raw: String = lines[idx]["raw"]
    var stripped := raw.strip_edges()
    if stripped.is_empty():
      block_lines.append("")
      idx += 1
      continue
    var indent := _count_leading_spaces(raw)
    if indent <= parent_indent:
      break
    if block_indent < 0:
      block_indent = indent
    block_lines.append(raw.substr(mini(block_indent, raw.length())))
    idx += 1

  while block_lines.size() > 0 and block_lines[block_lines.size() - 1].is_empty():
    block_lines.resize(block_lines.size() - 1)

  var joined := "\n".join(block_lines)
  if indicator == "|":
    joined = joined.strip_edges(false, true)
  return { "value": joined, "next_idx": idx }


static func _find_mapping_colon(text: String) -> int:
  var in_single := false
  var in_double := false
  var i := 0
  while i < text.length():
    var ch := text[i]
    if ch == "\\" and in_double:
      i += 2
      continue
    if ch == "'" and not in_double:
      in_single = not in_single
    elif ch == "\"" and not in_single:
      in_double = not in_double
    elif ch == "#" and not in_single and not in_double:
      break
    elif ch == ":" and not in_single and not in_double:
      if i + 1 >= text.length() or text[i + 1] == " ":
        return i
    i += 1
  return -1


static func _strip_inline_comment(text: String) -> String:
  var in_single := false
  var in_double := false
  var i := 0
  while i < text.length():
    var ch := text[i]
    if ch == "\\" and in_double:
      i += 2
      continue
    if ch == "'" and not in_double:
      in_single = not in_single
    elif ch == "\"" and not in_single:
      in_double = not in_double
    elif ch == "#" and not in_single and not in_double:
      if i == 0 or text[i - 1] == " ":
        return text.substr(0, i)
    i += 1
  return text


static func _parse_inline_list(raw: String) -> Array:
  var inner := raw.substr(1, raw.length() - 2).strip_edges()
  var out: Array = []
  if inner.is_empty():
    return out
  var cur := ""
  var in_single := false
  var in_double := false
  var i := 0
  while i < inner.length():
    var ch := inner[i]
    if ch == "\\" and in_double and i + 1 < inner.length():
      cur += inner.substr(i, 2)
      i += 2
      continue
    if ch == "'" and not in_double:
      in_single = not in_single
      cur += ch
    elif ch == "\"" and not in_single:
      in_double = not in_double
      cur += ch
    elif ch == "," and not in_single and not in_double:
      var item := _unquote(cur.strip_edges())
      if not item.is_empty():
        out.append(item)
      cur = ""
    else:
      cur += ch
    i += 1
  var tail := _unquote(cur.strip_edges())
  if not tail.is_empty():
    out.append(tail)
  return out


static func _parse_scalar(raw: String) -> String:
  var cleaned := _strip_inline_comment(raw).strip_edges()
  return _unquote(cleaned)


static func _unquote(s: String) -> String:
  if s.length() >= 2:
    if s.begins_with("\"") and s.ends_with("\""):
      var inner := s.substr(1, s.length() - 2)
      return inner.replace("\\n", "\n").replace("\\\"", "\"").replace("\\\\", "\\")
    if s.begins_with("'") and s.ends_with("'"):
      return s.substr(1, s.length() - 2).replace("''", "'")
  return s
