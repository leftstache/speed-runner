class_name RuleEvaluator
extends RefCounted


# Token types
const TOK_EOF := "eof"
const TOK_NUMBER := "number"
const TOK_MEM := "mem"
const TOK_LATCH := "latch"
const TOK_OP := "op"
const TOK_LPAREN := "lparen"
const TOK_RPAREN := "rparen"

const COMPARISON_OPS := ["==", "!=", "<", ">", "<=", ">="]


static func compile(expression: String) -> Dictionary:
  var lex := _tokenize(expression)
  if not lex["ok"]:
    return { "ok": false, "ast": {}, "error": lex["error"] }

  var tokens: Array = lex["tokens"]
  var state := { "tokens": tokens, "pos": 0, "error": "" }
  var ast := _parse_comparison(state)
  if not state["error"].is_empty():
    return { "ok": false, "ast": {}, "error": state["error"] }

  var cur: Dictionary = tokens[int(state["pos"])]
  if cur["type"] != TOK_EOF:
    return { "ok": false, "ast": {}, "error": "Unexpected token '%s'" % str(cur.get("raw", "")) }

  return { "ok": true, "ast": ast, "error": "" }


static func evaluate(ast: Dictionary, read_ram_u8: Callable, latches: Dictionary = {}) -> Variant:
  if ast.is_empty():
    return false
  var kind: String = ast.get("kind", "")
  match kind:
    "num":
      return int(ast["value"])
    "mem":
      var addr: int = ast["address"]
      var val := int(read_ram_u8.call(addr))
      return maxi(0, val)
    "latch":
      return int(latches.get(str(ast["name"]), 0))
    "unary":
      var inner := int(evaluate(ast["expr"], read_ram_u8, latches))
      var uop: String = ast["op"]
      if uop == "-":
        return -inner
      if uop == "~":
        return ~inner
      return inner
    "binary":
      var left := int(evaluate(ast["left"], read_ram_u8, latches))
      var right := int(evaluate(ast["right"], read_ram_u8, latches))
      var op: String = ast["op"]
      match op:
        "+":
          return left + right
        "-":
          return left - right
        "*":
          return left * right
        "/":
          if right == 0:
            return 0
          @warning_ignore("integer_division")
          return left / right
        "%":
          return 0 if right == 0 else (left % right)
        "&":
          return left & right
        "|":
          return left | right
        "^":
          return left ^ right
        "<<":
          return 0 if right < 0 else (left << mini(right, 62))
        ">>":
          return 0 if right < 0 else (left >> mini(right, 62))
        "==":
          return left == right
        "!=":
          return left != right
        "<":
          return left < right
        ">":
          return left > right
        "<=":
          return left <= right
        ">=":
          return left >= right
  return false


static func evaluate_bool(ast: Dictionary, read_ram_u8: Callable, latches: Dictionary = {}) -> bool:
  var result: Variant = evaluate(ast, read_ram_u8, latches)
  if result is bool:
    return result
  return int(result) != 0


static func _tokenize(expr: String) -> Dictionary:
  var tokens: Array = []
  var i := 0
  var n := expr.length()

  while i < n:
    var ch := expr[i]
    if ch == " " or ch == "\t" or ch == "\n" or ch == "\r":
      i += 1
      continue

    if ch == "(":
      tokens.append({ "type": TOK_LPAREN, "raw": "(" })
      i += 1
      continue
    if ch == ")":
      tokens.append({ "type": TOK_RPAREN, "raw": ")" })
      i += 1
      continue

    # Two-character comparison & shift operators
    if i + 1 < n:
      var two := expr.substr(i, 2)
      if two in ["==", "!=", "<=", ">=", "<<", ">>"]:
        tokens.append({ "type": TOK_OP, "value": two, "raw": two })
        i += 2
        continue

    # Single-character operators
    if ch in ["+", "-", "*", "/", "%", "<", ">", "&", "|", "^", "~"]:
      tokens.append({ "type": TOK_OP, "value": ch, "raw": ch })
      i += 1
      continue

    # Latch reference ($"name here") or Memory reference ($XXXX hex)
    if ch == "$":
      if i + 1 < n and expr[i + 1] == "\"":
        var j := i + 2
        var lname := ""
        var closed := false
        while j < n:
          var c := expr[j]
          if c == "\\" and j + 1 < n:
            lname += expr[j + 1]
            j += 2
            continue
          if c == "\"":
            closed = true
            j += 1
            break
          lname += c
          j += 1
        if not closed:
          return { "ok": false, "tokens": [], "error": "Unterminated latch name starting at index %d" % i }
        if lname.is_empty():
          return { "ok": false, "tokens": [], "error": "Empty latch name at index %d" % i }
        tokens.append({
          "type": TOK_LATCH,
          "value": lname,
          "raw": "$\"" + lname + "\"",
        })
        i = j
        continue
      var start := i + 1
      var j := start
      while j < n and _is_hex_digit(expr[j]):
        j += 1
      if j == start:
        return { "ok": false, "tokens": [], "error": "Expected hex address or \"latch\" after '$' at index %d" % i }
      var hex_str := expr.substr(start, j - start)
      tokens.append({
        "type": TOK_MEM,
        "value": ("0x" + hex_str).hex_to_int(),
        "raw": "$" + hex_str,
      })
      i = j
      continue

    # Numeric literal: 0xHEX or decimal
    if _is_digit(ch):
      if ch == "0" and i + 1 < n and (expr[i + 1] == "x" or expr[i + 1] == "X"):
        var start := i + 2
        var j := start
        while j < n and _is_hex_digit(expr[j]):
          j += 1
        if j == start:
          return { "ok": false, "tokens": [], "error": "Invalid hex literal at index %d" % i }
        var hex_str := expr.substr(start, j - start)
        tokens.append({
          "type": TOK_NUMBER,
          "value": ("0x" + hex_str).hex_to_int(),
          "raw": "0x" + hex_str,
        })
        i = j
        continue
      else:
        var j := i
        while j < n and _is_digit(expr[j]):
          j += 1
        var dec_str := expr.substr(i, j - i)
        tokens.append({
          "type": TOK_NUMBER,
          "value": dec_str.to_int(),
          "raw": dec_str,
        })
        i = j
        continue

    return { "ok": false, "tokens": [], "error": "Unexpected character '%s' at index %d" % [ch, i] }

  tokens.append({ "type": TOK_EOF, "raw": "" })
  return { "ok": true, "tokens": tokens, "error": "" }


static func _peek(state: Dictionary) -> Dictionary:
  var tokens: Array = state["tokens"]
  return tokens[int(state["pos"])]


static func _advance(state: Dictionary) -> Dictionary:
  var tok := _peek(state)
  state["pos"] = int(state["pos"]) + 1
  return tok


static func _parse_comparison(state: Dictionary) -> Dictionary:
  var left := _parse_bitwise_or(state)
  if not state["error"].is_empty():
    return {}
  var tok := _peek(state)
  if tok["type"] == TOK_OP and str(tok["value"]) in COMPARISON_OPS:
    var op: String = _advance(state)["value"]
    var right := _parse_bitwise_or(state)
    if not state["error"].is_empty():
      return {}
    return { "kind": "binary", "op": op, "left": left, "right": right }
  return left


static func _parse_bitwise_or(state: Dictionary) -> Dictionary:
  var left := _parse_bitwise_xor(state)
  if not state["error"].is_empty():
    return {}
  while true:
    var tok := _peek(state)
    if tok["type"] == TOK_OP and tok["value"] == "|":
      var op: String = _advance(state)["value"]
      var right := _parse_bitwise_xor(state)
      if not state["error"].is_empty():
        return {}
      left = { "kind": "binary", "op": op, "left": left, "right": right }
    else:
      break
  return left


static func _parse_bitwise_xor(state: Dictionary) -> Dictionary:
  var left := _parse_bitwise_and(state)
  if not state["error"].is_empty():
    return {}
  while true:
    var tok := _peek(state)
    if tok["type"] == TOK_OP and tok["value"] == "^":
      var op: String = _advance(state)["value"]
      var right := _parse_bitwise_and(state)
      if not state["error"].is_empty():
        return {}
      left = { "kind": "binary", "op": op, "left": left, "right": right }
    else:
      break
  return left


static func _parse_bitwise_and(state: Dictionary) -> Dictionary:
  var left := _parse_shift(state)
  if not state["error"].is_empty():
    return {}
  while true:
    var tok := _peek(state)
    if tok["type"] == TOK_OP and tok["value"] == "&":
      var op: String = _advance(state)["value"]
      var right := _parse_shift(state)
      if not state["error"].is_empty():
        return {}
      left = { "kind": "binary", "op": op, "left": left, "right": right }
    else:
      break
  return left


static func _parse_shift(state: Dictionary) -> Dictionary:
  var left := _parse_additive(state)
  if not state["error"].is_empty():
    return {}
  while true:
    var tok := _peek(state)
    if tok["type"] == TOK_OP and (tok["value"] == "<<" or tok["value"] == ">>"):
      var op: String = _advance(state)["value"]
      var right := _parse_additive(state)
      if not state["error"].is_empty():
        return {}
      left = { "kind": "binary", "op": op, "left": left, "right": right }
    else:
      break
  return left


static func _parse_additive(state: Dictionary) -> Dictionary:
  var left := _parse_multiplicative(state)
  if not state["error"].is_empty():
    return {}
  while true:
    var tok := _peek(state)
    if tok["type"] == TOK_OP and (tok["value"] == "+" or tok["value"] == "-"):
      var op: String = _advance(state)["value"]
      var right := _parse_multiplicative(state)
      if not state["error"].is_empty():
        return {}
      left = { "kind": "binary", "op": op, "left": left, "right": right }
    else:
      break
  return left


static func _parse_multiplicative(state: Dictionary) -> Dictionary:
  var left := _parse_unary(state)
  if not state["error"].is_empty():
    return {}
  while true:
    var tok := _peek(state)
    if tok["type"] == TOK_OP and (tok["value"] == "*" or tok["value"] == "/" or tok["value"] == "%"):
      var op: String = _advance(state)["value"]
      var right := _parse_unary(state)
      if not state["error"].is_empty():
        return {}
      left = { "kind": "binary", "op": op, "left": left, "right": right }
    else:
      break
  return left


static func _parse_unary(state: Dictionary) -> Dictionary:
  var tok := _peek(state)
  if tok["type"] == TOK_OP and (tok["value"] == "-" or tok["value"] == "+" or tok["value"] == "~"):
    var op: String = _advance(state)["value"]
    var inner := _parse_unary(state)
    if not state["error"].is_empty():
      return {}
    return { "kind": "unary", "op": op, "expr": inner }
  return _parse_primary(state)


static func _parse_primary(state: Dictionary) -> Dictionary:
  var tok := _peek(state)
  if tok["type"] == TOK_NUMBER:
    _advance(state)
    return { "kind": "num", "value": int(tok["value"]) }
  if tok["type"] == TOK_MEM:
    _advance(state)
    return { "kind": "mem", "address": int(tok["value"]) }
  if tok["type"] == TOK_LATCH:
    _advance(state)
    return { "kind": "latch", "name": str(tok["value"]) }
  if tok["type"] == TOK_LPAREN:
    _advance(state)
    var inner := _parse_comparison(state)
    if not state["error"].is_empty():
      return {}
    var closing := _peek(state)
    if closing["type"] != TOK_RPAREN:
      state["error"] = "Expected closing ')'"
      return {}
    _advance(state)
    return inner

  state["error"] = "Expected number, memory address ($XXXX), or '(' near '%s'" % str(tok.get("raw", ""))
  return {}


static func _is_digit(ch: String) -> bool:
  var code := ch.unicode_at(0)
  return code >= 48 and code <= 57


static func _is_hex_digit(ch: String) -> bool:
  var code := ch.unicode_at(0)
  return (code >= 48 and code <= 57) or (code >= 65 and code <= 70) or (code >= 97 and code <= 102)
