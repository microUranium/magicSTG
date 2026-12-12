extends RefCounted
class_name PlayerAttackPatternFactory

# プレイヤー用AttackPatternをItemInstanceから動的生成するファクトリー


static func create_pattern_from_item_instance(item_inst: ItemInstance) -> AttackPattern:
  """ItemInstanceからプレイヤー用AttackPatternを生成"""
  if not item_inst.prototype is AttackCoreItem:
    push_error("PlayerAttackPatternFactory: ItemInstance does not contain AttackCoreItem.")
    return null

  var attack_core_item = item_inst.prototype as AttackCoreItem
  var pattern = AttackPattern.new()
  if not attack_core_item.attack_pattern:
    # コアタイプによってパターンタイプを決定
    _determine_pattern_type(pattern, attack_core_item)

    # プレイヤー用のデフォルト設定
    pattern.target_group = "enemies"
    pattern.bullet_count = 1
    pattern.direction_type = AttackPattern.DirectionType.FIXED
    pattern.base_direction = Vector2.UP
  else:
    # 既存のパターンを使用
    pattern = attack_core_item.attack_pattern.duplicate() as AttackPattern
    # duplicate() は浅いコピーのため、サブリソースは .tres 上の実体を共有したままになる。
    # エンチャントで書き換える on_hit_pattern だけは複製し、同じ .tres を使う
    # 他のコア・敵弾へ値が波及しないようにする。
    if pattern.on_hit_pattern:
      pattern.on_hit_pattern = pattern.on_hit_pattern.duplicate() as AttackPattern

  # 基本設定をAttackCoreItemから取得
  if attack_core_item.damage_base > 0:
    pattern.damage = attack_core_item.damage_base

  if attack_core_item.cooldown_sec_base > 0:
    pattern.burst_delay = attack_core_item.cooldown_sec_base

  # 弾丸シーンの設定
  if attack_core_item.projectile_scene:
    pattern.bullet_scene = attack_core_item.projectile_scene

  # 基本修正値から弾速を取得
  var base_speed = attack_core_item.base_modifiers.get("bullet_speed", 400.0)
  pattern.bullet_speed = base_speed

  return pattern


static func _determine_pattern_type(
  pattern: AttackPattern, attack_core_item: AttackCoreItem
) -> void:
  """AttackCoreItemのcore_sceneからパターンタイプを決定"""
  if not attack_core_item.core_scene:
    return

  # BeamCoreの場合
  if attack_core_item.pattern_type == AttackCoreItem.PatternType.BEAM:
    pattern.pattern_type = AttackPattern.PatternType.BEAM
    pattern.beam_scene = attack_core_item.projectile_scene
    pattern.beam_duration = _base_beam_duration(attack_core_item)
    pattern.continuous_damage = true
    # 既定値 (0, 50) のままだとビームが精霊から下にずれるため、プレイヤーのビームは精霊の位置から出す
    pattern.beam_offset = Vector2.ZERO
  # ProjectileCoreや他の場合
  else:
    pattern.pattern_type = AttackPattern.PatternType.SINGLE_SHOT


static func update_pattern_from_enchantments(
  pattern: AttackPattern, item_inst: ItemInstance
) -> void:
  """エンチャントによるパターンの動的更新（必要に応じて）"""
  if not item_inst.prototype is AttackCoreItem:
    push_error("PlayerAttackPatternFactory: ItemInstance does not contain AttackCoreItem.")

  # ダメージの更新
  pattern.damage = int(
    _apply_enchantment_modifiers(item_inst, item_inst.prototype.damage_base, "damage")
  )

  # 弾速の更新
  var base_speed = item_inst.prototype.base_modifiers.get("bullet_speed", 400.0)
  pattern.bullet_speed = _apply_enchantment_modifiers(item_inst, base_speed, "bullet_speed")

  # 残留時間の更新
  var base_lifetime = pattern.bullet_lifetime
  if base_lifetime > 0:
    pattern.bullet_lifetime = _apply_enchantment_modifiers(
      item_inst, base_lifetime, "bullet_lifetime"
    )
  else:
    pattern.bullet_lifetime = 0.0  # デフォルトは無限

  # クールダウン時間の更新
  var cooldown_sec = _apply_enchantment_modifiers(
    item_inst, item_inst.prototype.cooldown_sec_base, "cooldown"
  )
  cooldown_sec = max(cooldown_sec, 0.02)  # 最低クールダウンは 0.02 秒
  pattern.burst_delay = cooldown_sec

  # 貫通回数の更新
  pattern.penetration_count = int(
    _apply_enchantment_modifiers(item_inst, pattern.penetration_count, "penetration")
  )

  # ビームの持続時間の更新（beam_duration_pct / beam_duration_add を持つエンチャントで伸びる）
  # 常にアイテムデータの基本値を基準にして、再計算しても加算が重ならないようにする
  if pattern.pattern_type == AttackPattern.PatternType.BEAM:
    pattern.beam_duration = _apply_enchantment_modifiers(
      item_inst, _base_beam_duration(item_inst.prototype), "beam_duration"
    )

  # 弾数の更新
  var base_bullet_count = pattern.bullet_count
  pattern.bullet_count = max(
    1, int(_apply_enchantment_modifiers(item_inst, base_bullet_count, "bullet_count"))
  )

  # 扇の角度の更新
  # pattern 側の現在値を基準にすると呼び出しのたびに加算が重なるため、
  # 常に prototype.attack_pattern の角度（パターン未定義なら 0）を基準にして冪等にする。
  var base_spread := 0.0
  if item_inst.prototype.attack_pattern:
    base_spread = item_inst.prototype.attack_pattern.angle_spread
  pattern.angle_spread = clampf(
    _apply_enchantment_modifiers(item_inst, base_spread, "angle_spread"), 0.0, 360.0
  )

  # 追尾（エンチャント）の更新
  # pattern 側の現在値を基準にすると呼び出しのたびに加算が重なるため、
  # 常に prototype の基本値（未付与なら 0）を基準にして冪等にする。
  var base_homing: float = item_inst.prototype.base_modifiers.get("homing_correction_px", 0.0)
  pattern.homing_correction_px = max(
    0.0, _apply_enchantment_modifiers(item_inst, base_homing, "homing_correction_px")
  )
  # 高レベルの追尾は、ロックできる角度と角速度上限も広げる（真横の敵まで曲がり切れるように）
  var proto_pattern: AttackPattern = item_inst.prototype.attack_pattern
  var base_lock_angle: float = (
    proto_pattern.homing_lock_angle_deg
    if proto_pattern
    else AttackPattern.new().homing_lock_angle_deg
  )
  var base_max_turn: float = (
    proto_pattern.homing_max_turn_rate_deg
    if proto_pattern
    else AttackPattern.new().homing_max_turn_rate_deg
  )
  pattern.homing_lock_angle_deg = clampf(
    _apply_enchantment_modifiers(item_inst, base_lock_angle, "homing_lock_angle_deg"), 0.0, 180.0
  )
  pattern.homing_max_turn_rate_deg = max(
    0.0, _apply_enchantment_modifiers(item_inst, base_max_turn, "homing_max_turn_rate_deg")
  )
  # SHOT_ON_HIT の二次弾にも同じ追尾設定を引き継ぐ
  if pattern.on_hit_pattern:
    pattern.on_hit_pattern.homing_correction_px = pattern.homing_correction_px
    pattern.on_hit_pattern.homing_distance = pattern.homing_distance
    pattern.on_hit_pattern.homing_start_distance = pattern.homing_start_distance
    pattern.on_hit_pattern.homing_lock_angle_deg = pattern.homing_lock_angle_deg
    pattern.on_hit_pattern.homing_max_turn_rate_deg = pattern.homing_max_turn_rate_deg
    pattern.on_hit_pattern.homing_relock_on_target_lost = pattern.homing_relock_on_target_lost

  # 拡散弾数の更新（SHOT_ON_HITパターンの場合）
  if pattern.on_hit_pattern:
    var base_spread_count = item_inst.prototype.base_modifiers.get(
      "spread_bullet_count", pattern.on_hit_pattern.bullet_count
    )
    pattern.on_hit_pattern.bullet_count = max(
      1, int(_apply_enchantment_modifiers(item_inst, base_spread_count, "spread_bullet_count"))
    )


static func _apply_enchantment_modifiers(
  item_inst: ItemInstance, base_value: float, modifier_key: String
) -> float:
  return (
    base_value * (1.0 + _sum_enchant_modifier(item_inst, modifier_key + "_pct"))
    + _sum_enchant_modifier(item_inst, modifier_key + "_add")
  )


static func _sum_enchant_modifier(item_inst: ItemInstance, key: String) -> float:
  var total := 0.0
  if not item_inst:
    return total
  for enc in item_inst.enchantments:
    var modifiers: Dictionary = enc.get_modifiers(item_inst.enchantments[enc])
    total += modifiers.get(key, 0.0)
  return total


static func _base_beam_duration(attack_core_item: AttackCoreItem) -> float:
  """ビームの基本持続時間（アイテムデータの beam_duration_sec。未設定なら 2.0 秒）"""
  return float(attack_core_item.base_modifiers.get("beam_duration_sec", 2.0))
