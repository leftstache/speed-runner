class_name RomPatcher
extends RefCounted


static var _crc32_table: PackedInt64Array = PackedInt64Array()


static func _ensure_crc32_table() -> void:
  if not _crc32_table.is_empty():
    return
  _crc32_table.resize(256)
  for i in range(256):
    var c: int = i
    for _bit in range(8):
      if (c & 1) != 0:
        c = 0xEDB88320 ^ ((c >> 1) & 0x7FFFFFFF)
      else:
        c = (c >> 1) & 0x7FFFFFFF
    _crc32_table[i] = c & 0xFFFFFFFF


static func compute_crc32(data: PackedByteArray, length: int = -1) -> int:
  _ensure_crc32_table()
  var n := data.size() if length < 0 else mini(length, data.size())
  var crc: int = 0xFFFFFFFF
  for i in range(n):
    var idx := (crc ^ data[i]) & 0xFF
    crc = (_crc32_table[idx] ^ ((crc >> 8) & 0x00FFFFFF)) & 0xFFFFFFFF
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF


static func _sha256_bytes(data: PackedByteArray) -> String:
  var ctx := HashingContext.new()
  ctx.start(HashingContext.HASH_SHA256)
  if not data.is_empty():
    ctx.update(data)
  return ctx.finish().hex_encode().to_lower()


static func _read_u32_le(data: PackedByteArray, offset: int) -> int:
  return (
    int(data[offset])
    | (int(data[offset + 1]) << 8)
    | (int(data[offset + 2]) << 16)
    | (int(data[offset + 3]) << 24)
  ) & 0xFFFFFFFF


static func _read_vlq(data: PackedByteArray, pos_ref: Array) -> int:
  var pos: int = int(pos_ref[0])
  var value: int = 0
  var shift: int = 1
  while true:
    if pos >= data.size():
      pos_ref[0] = pos
      return -1
    var x: int = data[pos]
    pos += 1
    value += (x & 0x7F) * shift
    if (x & 0x80) != 0:
      break
    shift <<= 7
    value += shift
  pos_ref[0] = pos
  return value


static func apply_patch_bytes(source: PackedByteArray, patch: PackedByteArray, patch_name: String = "") -> Dictionary:
  if patch.size() >= 5 and patch[0] == 0x50 and patch[1] == 0x41 and patch[2] == 0x54 and patch[3] == 0x43 and patch[4] == 0x48:
    return _apply_ips(source, patch, false)
  if patch.size() >= 5 and patch[0] == 0x49 and patch[1] == 0x50 and patch[2] == 0x53 and patch[3] == 0x33 and patch[4] == 0x32:
    return _apply_ips(source, patch, true)
  if patch.size() >= 4 and patch[0] == 0x42 and patch[1] == 0x50 and patch[2] == 0x53 and patch[3] == 0x31:
    return _apply_bps(source, patch)
  if patch.size() >= 4 and patch[0] == 0x55 and patch[1] == 0x50 and patch[2] == 0x53 and patch[3] == 0x31:
    return _apply_ups(source, patch)
  var label := patch_name if not patch_name.is_empty() else "patch"
  return { "ok": false, "data": PackedByteArray(), "error": "Unsupported patch format for '%s' (expected IPS, IPS32, BPS, or UPS)." % label }


static func _apply_ips(source: PackedByteArray, patch: PackedByteArray, is_ips32: bool) -> Dictionary:
  var out := source.duplicate()
  var pos := 5
  var offset_bytes := 4 if is_ips32 else 3
  var total := patch.size()

  while pos < total:
    if is_ips32:
      if pos + 4 <= total and patch[pos] == 0x45 and patch[pos + 1] == 0x45 and patch[pos + 2] == 0x4F and patch[pos + 3] == 0x46:
        pos += 4
        if pos + 4 == total:
          var trunc_len := (int(patch[pos]) << 24) | (int(patch[pos + 1]) << 16) | (int(patch[pos + 2]) << 8) | int(patch[pos + 3])
          if trunc_len >= 0 and trunc_len < out.size():
            out.resize(trunc_len)
        return { "ok": true, "data": out, "error": "" }
    else:
      if pos + 3 <= total and patch[pos] == 0x45 and patch[pos + 1] == 0x4F and patch[pos + 2] == 0x46:
        pos += 3
        if pos + 3 == total:
          var trunc_len := (int(patch[pos]) << 16) | (int(patch[pos + 1]) << 8) | int(patch[pos + 2])
          if trunc_len >= 0 and trunc_len < out.size():
            out.resize(trunc_len)
        return { "ok": true, "data": out, "error": "" }

    if pos + offset_bytes + 2 > total:
      return { "ok": false, "data": PackedByteArray(), "error": "IPS patch truncated unexpectedly." }

    var offset := 0
    for _i in range(offset_bytes):
      offset = (offset << 8) | int(patch[pos])
      pos += 1

    var rec_size := (int(patch[pos]) << 8) | int(patch[pos + 1])
    pos += 2

    if rec_size == 0:
      if pos + 3 > total:
        return { "ok": false, "data": PackedByteArray(), "error": "IPS RLE record truncated." }
      var rle_len := (int(patch[pos]) << 8) | int(patch[pos + 1])
      var rle_val := int(patch[pos + 2])
      pos += 3
      var needed := offset + rle_len
      if needed > out.size():
        var old_sz := out.size()
        out.resize(needed)
        for z in range(old_sz, needed):
          out[z] = 0
      for k in range(rle_len):
        out[offset + k] = rle_val
    else:
      if pos + rec_size > total:
        return { "ok": false, "data": PackedByteArray(), "error": "IPS data record exceeds patch size." }
      var needed := offset + rec_size
      if needed > out.size():
        var old_sz := out.size()
        out.resize(needed)
        for z in range(old_sz, needed):
          out[z] = 0
      for k in range(rec_size):
        out[offset + k] = patch[pos + k]
      pos += rec_size

  return { "ok": false, "data": PackedByteArray(), "error": "IPS patch missing EOF marker." }


static func _apply_bps(source: PackedByteArray, patch: PackedByteArray) -> Dictionary:
  if patch.size() < 16:
    return { "ok": false, "data": PackedByteArray(), "error": "BPS patch is too small." }

  var footer_pos := patch.size() - 12
  var expected_source_crc := _read_u32_le(patch, footer_pos)
  var expected_target_crc := _read_u32_le(patch, footer_pos + 4)
  var expected_patch_crc := _read_u32_le(patch, footer_pos + 8)

  var actual_patch_crc := compute_crc32(patch, patch.size() - 4)
  if actual_patch_crc != expected_patch_crc:
    return { "ok": false, "data": PackedByteArray(), "error": "BPS patch checksum mismatch." }

  var actual_source_crc := compute_crc32(source)
  if actual_source_crc != expected_source_crc:
    return { "ok": false, "data": PackedByteArray(), "error": "BPS source ROM checksum mismatch." }

  var pos_ref := [4]
  var source_size := _read_vlq(patch, pos_ref)
  var target_size := _read_vlq(patch, pos_ref)
  var metadata_size := _read_vlq(patch, pos_ref)
  if source_size < 0 or target_size < 0 or metadata_size < 0:
    return { "ok": false, "data": PackedByteArray(), "error": "BPS header is malformed." }
  if source.size() != source_size:
    return { "ok": false, "data": PackedByteArray(), "error": "BPS source size mismatch (expected %d B, got %d B)." % [source_size, source.size()] }

  pos_ref[0] = int(pos_ref[0]) + metadata_size
  if int(pos_ref[0]) > footer_pos:
    return { "ok": false, "data": PackedByteArray(), "error": "BPS metadata exceeds patch length." }

  var out := PackedByteArray()
  out.resize(target_size)
  var out_offset := 0
  var source_rel_offset := 0
  var target_rel_offset := 0

  while int(pos_ref[0]) < footer_pos:
    var cmd := _read_vlq(patch, pos_ref)
    if cmd < 0:
      return { "ok": false, "data": PackedByteArray(), "error": "BPS command stream truncated." }
    var action := cmd & 3
    var length := (cmd >> 2) + 1

    match action:
      0:
        # SourceRead
        if out_offset + length > target_size or out_offset + length > source.size():
          return { "ok": false, "data": PackedByteArray(), "error": "BPS SourceRead out of bounds." }
        for _i in range(length):
          out[out_offset] = source[out_offset]
          out_offset += 1
      1:
        # TargetRead
        var p: int = int(pos_ref[0])
        if p + length > footer_pos or out_offset + length > target_size:
          return { "ok": false, "data": PackedByteArray(), "error": "BPS TargetRead out of bounds." }
        for _i in range(length):
          out[out_offset] = patch[p]
          out_offset += 1
          p += 1
        pos_ref[0] = p
      2:
        # SourceCopy
        var delta_raw := _read_vlq(patch, pos_ref)
        if delta_raw < 0:
          return { "ok": false, "data": PackedByteArray(), "error": "BPS SourceCopy offset truncated." }
        var delta := -(delta_raw >> 1) if (delta_raw & 1) != 0 else (delta_raw >> 1)
        source_rel_offset += delta
        if source_rel_offset < 0 or source_rel_offset + length > source.size() or out_offset + length > target_size:
          return { "ok": false, "data": PackedByteArray(), "error": "BPS SourceCopy out of bounds." }
        for _i in range(length):
          out[out_offset] = source[source_rel_offset]
          out_offset += 1
          source_rel_offset += 1
      3:
        # TargetCopy
        var delta_raw := _read_vlq(patch, pos_ref)
        if delta_raw < 0:
          return { "ok": false, "data": PackedByteArray(), "error": "BPS TargetCopy offset truncated." }
        var delta := -(delta_raw >> 1) if (delta_raw & 1) != 0 else (delta_raw >> 1)
        target_rel_offset += delta
        if target_rel_offset < 0 or out_offset + length > target_size:
          return { "ok": false, "data": PackedByteArray(), "error": "BPS TargetCopy out of bounds." }
        for _i in range(length):
          if target_rel_offset >= out_offset:
            return { "ok": false, "data": PackedByteArray(), "error": "BPS TargetCopy referenced unwritten byte." }
          out[out_offset] = out[target_rel_offset]
          out_offset += 1
          target_rel_offset += 1

  if out_offset != target_size:
    return { "ok": false, "data": PackedByteArray(), "error": "BPS output size mismatch." }

  var actual_target_crc := compute_crc32(out)
  if actual_target_crc != expected_target_crc:
    return { "ok": false, "data": PackedByteArray(), "error": "BPS output checksum mismatch." }

  return { "ok": true, "data": out, "error": "" }


static func _apply_ups(source: PackedByteArray, patch: PackedByteArray) -> Dictionary:
  if patch.size() < 16:
    return { "ok": false, "data": PackedByteArray(), "error": "UPS patch is too small." }

  var footer_pos := patch.size() - 12
  var expected_input_crc := _read_u32_le(patch, footer_pos)
  var expected_output_crc := _read_u32_le(patch, footer_pos + 4)
  var expected_patch_crc := _read_u32_le(patch, footer_pos + 8)

  var actual_patch_crc := compute_crc32(patch, patch.size() - 4)
  if actual_patch_crc != expected_patch_crc:
    return { "ok": false, "data": PackedByteArray(), "error": "UPS patch checksum mismatch." }

  var actual_source_crc := compute_crc32(source)
  if actual_source_crc != expected_input_crc:
    return { "ok": false, "data": PackedByteArray(), "error": "UPS source ROM checksum mismatch." }

  var pos_ref := [4]
  var input_size := _read_vlq(patch, pos_ref)
  var output_size := _read_vlq(patch, pos_ref)
  if input_size < 0 or output_size < 0:
    return { "ok": false, "data": PackedByteArray(), "error": "UPS header is malformed." }
  if source.size() != input_size:
    return { "ok": false, "data": PackedByteArray(), "error": "UPS source size mismatch (expected %d B, got %d B)." % [input_size, source.size()] }

  var out := PackedByteArray()
  out.resize(output_size)
  var copy_len := mini(source.size(), output_size)
  for i in range(copy_len):
    out[i] = source[i]
  for i in range(copy_len, output_size):
    out[i] = 0

  var rel_offset := 0
  while int(pos_ref[0]) < footer_pos:
    var skip := _read_vlq(patch, pos_ref)
    if skip < 0:
      return { "ok": false, "data": PackedByteArray(), "error": "UPS record offset truncated." }
    rel_offset += skip
    var p: int = int(pos_ref[0])
    while p < footer_pos:
      var xor_byte: int = patch[p]
      p += 1
      if xor_byte == 0:
        rel_offset += 1
        break
      if rel_offset >= output_size:
        return { "ok": false, "data": PackedByteArray(), "error": "UPS XOR write out of bounds." }
      var base_byte := int(source[rel_offset]) if rel_offset < source.size() else 0
      out[rel_offset] = (base_byte ^ xor_byte) & 0xFF
      rel_offset += 1
    pos_ref[0] = p

  var actual_output_crc := compute_crc32(out)
  if actual_output_crc != expected_output_crc:
    return { "ok": false, "data": PackedByteArray(), "error": "UPS output checksum mismatch." }

  return { "ok": true, "data": out, "error": "" }


static func materialize_patched_rom(
    base_rom_path: String,
    challenge: ChallengeData,
    cache_dir_override: String = ""
) -> Dictionary:
  if challenge == null or challenge.rom_patches.is_empty():
    return { "ok": true, "path": base_rom_path, "cached": false, "error": "" }

  if not FileAccess.file_exists(base_rom_path):
    return { "ok": false, "path": "", "cached": false, "error": "Base ROM not found: %s" % base_rom_path }

  var base_bytes := FileAccess.get_file_as_bytes(base_rom_path)
  if base_bytes.is_empty():
    return { "ok": false, "path": "", "cached": false, "error": "Could not read base ROM: %s" % base_rom_path }

  var patch_blobs: Array[Dictionary] = []
  var key_parts: PackedStringArray = [_sha256_bytes(base_bytes)]
  for rel_path in challenge.rom_patches:
    var pbytes := ChallengeLoader.read_challenge_entry(challenge.file_path, rel_path)
    if pbytes.is_empty():
      return {
        "ok": false,
        "path": "",
        "cached": false,
        "error": "ROM patch '%s' not found in challenge '%s'." % [rel_path, challenge.name],
      }
    patch_blobs.append({ "name": rel_path, "bytes": pbytes })
    key_parts.append(rel_path)
    key_parts.append(_sha256_bytes(pbytes))

  var cache_key := _sha256_bytes("|".join(key_parts).to_utf8_buffer()).substr(0, 24)
  var ext := base_rom_path.get_extension().to_lower()
  var cache_dir := cache_dir_override if not cache_dir_override.is_empty() else CoreResolver.get_patch_cache_dir()
  DirAccess.make_dir_recursive_absolute(cache_dir)
  var cached_filename := "%s.%s" % [cache_key, ext] if not ext.is_empty() else cache_key
  var cached_path := cache_dir.path_join(cached_filename)

  if FileAccess.file_exists(cached_path):
    var check_f := FileAccess.open(cached_path, FileAccess.READ)
    if check_f != null and check_f.get_length() > 0:
      check_f.close()
      return { "ok": true, "path": cached_path, "cached": true, "error": "" }

  var current := base_bytes
  for pentry in patch_blobs:
    var pname := str(pentry["name"])
    var pbytes: PackedByteArray = pentry["bytes"]
    var res := apply_patch_bytes(current, pbytes, pname)
    if not bool(res.get("ok", false)):
      return {
        "ok": false,
        "path": "",
        "cached": false,
        "error": "Failed applying patch '%s': %s" % [pname, str(res.get("error", "unknown error"))],
      }
    current = res["data"]

  var tmp_path := cached_path + ".tmp"
  var out_f := FileAccess.open(tmp_path, FileAccess.WRITE)
  if out_f == null:
    return {
      "ok": false,
      "path": "",
      "cached": false,
      "error": "Failed to write patched ROM cache file: %s" % cached_path,
    }
  out_f.store_buffer(current)
  out_f.close()
  if FileAccess.file_exists(cached_path):
    DirAccess.remove_absolute(cached_path)
  DirAccess.rename_absolute(tmp_path, cached_path)

  return { "ok": true, "path": cached_path, "cached": false, "error": "" }
