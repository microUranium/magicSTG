extends GaugeProvider
class_name AttackCoreBase

const MIN_PLAYER_COOLDOWN := 1.0 / 60.0  # プレイヤー魔法クールタイムの下限（必死の加護など）

#---------------------------------------------------------------------
# Signals
#---------------------------------------------------------------------
signal core_ready_to_fire  # クールタイムが完了（撃てる）
signal core_fired  # 実際に発射した瞬間
signal core_cooldown_updated(elapsed, max)  # HUD ゲージ用

#---------------------------------------------------------------------
# Exported Properties
#---------------------------------------------------------------------
@export var cooldown_sec: float = 1.0  # 1 発ごとのクールタイム
@export var auto_start := true  # 生成直後に連射を始めるか
@export var attack_pattern: AttackPattern:
  set = set_attack_pattern
@export var player_mode: bool = false
@export var show_gauge_ui: bool = false

#---------------------------------------------------------------------
# Runtime State
#---------------------------------------------------------------------
var _cooling: bool = false
var _paused: bool = false
var _firing: bool = false  # _do_fire() 実行中（連射コルーチンが進行中）
var _cool_remaining: float = 0.0  # ポーズ時に退避したクールタイム残り時間
var _cool_timer: SceneTreeTimer
var _owner_actor: Node2D = null  # 親ノード (Fairy / Enemy) を保持
var _proto: AttackCoreItem
var _last_fire_success: bool = false
var item_inst: ItemInstance:
  set(v):
    item_inst = v
    gauge_icon = v.prototype.icon
    _proto = v.prototype as AttackCoreItem
    _update_attack_pattern_stats()


#---------------------------------------------------------------------
# AttackPattern 管理
#---------------------------------------------------------------------
func set_attack_pattern(new_pattern: AttackPattern) -> void:
  """攻撃パターンを設定"""
  var old_pattern = attack_pattern
  attack_pattern = new_pattern

  # パターン変更時の処理
  _on_pattern_changed(old_pattern, new_pattern)

  if old_pattern != new_pattern:
    emit_signal("pattern_changed", new_pattern)


func _on_pattern_changed(old_pattern: AttackPattern, new_pattern: AttackPattern) -> void:
  """パターン変更時の共通処理"""
  # クールダウンタイムをパターンから更新
  if new_pattern and new_pattern.burst_delay > 0:
    cooldown_sec = new_pattern.burst_delay

    # デバッグログ
    if new_pattern.pattern_type == AttackPattern.PatternType.BURST_WITH_TRACKING:
      print(
        "[AttackCoreBase] Pattern changed: cooldown_sec set to burst_delay = ",
        new_pattern.burst_delay
      )

  # 自動発射設定をパターンから更新
  if new_pattern:
    auto_start = new_pattern.auto_start

    # 子クラスでの追加処理
  _on_pattern_changed_impl(old_pattern, new_pattern)


func _on_pattern_changed_impl(old_pattern: AttackPattern, new_pattern: AttackPattern) -> void:
  """子クラスでオーバーライドするパターン変更処理"""
  pass


#---------------------------------------------------------------------
# Public API
#---------------------------------------------------------------------
func trigger() -> void:
  # ツリー外（シーン切り替え直後など）では get_tree() が null なので発射しない
  if not is_inside_tree() or not can_fire():
    return
  _firing = true
  var success = await _do_fire()
  _firing = false

  # 発射中にツリーから外れた（シーン切り替え直後など）場合は以降の処理をしない
  if not is_inside_tree():
    return

  if success:
    emit_signal("core_fired")
    _start_cooldown()


func force_fire() -> void:
  """強制発射（クールダウン無視）"""
  if _paused or not is_inside_tree():
    return

  _firing = true
  var success = await _do_fire()
  _firing = false

  if not is_inside_tree():
    return

  if success:
    emit_signal("core_fired")


func restart_cooldown(seconds: float) -> void:
  """次に撃つまでの待ち時間を seconds にし直す（撃った後は cooldown_sec の周期に戻る）。
  同時に作った複数のコアの撃つタイミングをずらすときに使う"""
  if not is_inside_tree():
    return
  var saved := cooldown_sec
  cooldown_sec = seconds
  _start_cooldown()
  cooldown_sec = saved


func get_cooldown_time_left() -> float:
  """次に撃つまでの残りの待ち時間（秒）。待っていなければ 0"""
  if _cooling and _cool_timer:
    return _cool_timer.time_left
  return 0.0


func can_fire() -> bool:
  """発射可能かチェック"""
  return not _paused and not _cooling


func set_owner_actor(new_owner: Node) -> void:
  # 親ノード (Fairy / Enemy) を設定する
  # これにより、弾やビームが親の位置を基準に生成される
  if new_owner and new_owner is Node2D:
    _owner_actor = new_owner
  else:
    push_warning("AttackCoreBase: set_owner_actor called with invalid node type. Expected Node2D.")


#---------------------------------------------------------------------
# Virtual (override in child)
#---------------------------------------------------------------------
func _do_fire() -> bool:
  # ProjectileCore / BeamCore などが弾やビームを生成する処理を書く
  if is_inside_tree():
    await get_tree().process_frame  # 最低限のawait
  _last_fire_success = false
  push_warning("AttackCoreBase: _do_fire() is not implemented in child class.")
  return false


#---------------------------------------------------------------------
# Internal
#---------------------------------------------------------------------
func _ready():
  show_on_hud = player_mode and show_gauge_ui
  super._ready()
  add_to_group("attack_cores")

  # プレイヤーモード時にAttackPatternを動的生成
  if player_mode and item_inst and not attack_pattern:
    _generate_attack_pattern_from_item()
    _update_attack_pattern_stats()
    init_gauge("cooldown", 100, 0, _proto.display_name)

  # パターンの初期検証
  _validate_pattern()
  if auto_start:
    _start_cooldown()


func _validate_pattern():
  """パターンの有効性を検証"""
  if not attack_pattern:
    push_warning("AttackCoreBase: No attack pattern assigned.")
    return

  match attack_pattern.pattern_type:
    AttackPattern.PatternType.BEAM:
      if not attack_pattern.beam_scene:
        push_warning("AttackCoreBase: Beam pattern has no beam scene.")
    _:
      if not attack_pattern.bullet_scene:
        push_warning("AttackCoreBase: Attack pattern has no bullet scene.")


func _validate_enchantments() -> bool:
  """装着エンチャントの互換性チェック"""
  if not item_inst:
    return true
  var available_keys = _get_available_enchant_keys()
  for enc in item_inst.enchantments:
    var modifiers = enc.get_modifiers(item_inst.enchantments[enc])
    for key in modifiers.keys():
      if not _is_compatible_enchant_key(key, available_keys):
        push_warning("Incompatible enchantment: %s" % key)
        return false
  return true


func _get_available_enchant_keys() -> Array[String]:
  """このコアが対応するエンチャントキーを返す"""
  return [
    "damage",
    "bullet_speed",
    "cooldown",
    "penetration",
    "bullet_count",
    "angle_spread",
    "spread_bullet_count",
    "beam_duration",
    "homing_correction_px",
    "homing_lock_angle_deg",
    "homing_max_turn_rate_deg"
  ]


func _is_compatible_enchant_key(key: String, available_keys: Array[String]) -> bool:
  """エンチャントキーが対応しているかチェック"""
  return key in available_keys


func _generate_attack_pattern_from_item() -> void:
  """ItemInstanceからAttackPatternを動的生成"""
  if not item_inst or not _proto:
    return

  attack_pattern = PlayerAttackPatternFactory.create_pattern_from_item_instance(item_inst)
  if attack_pattern:
    print_debug("AttackCoreBase: Generated attack pattern from item: %s" % _proto.display_name)
  else:
    push_warning("AttackCoreBase: Failed to generate attack pattern from item.")


func _update_attack_pattern_stats() -> void:
  """エンチャント適用後にAttackPatternの値を更新"""
  if player_mode and item_inst and attack_pattern:
    PlayerAttackPatternFactory.update_pattern_from_enchantments(attack_pattern, item_inst)
    set_attack_pattern(attack_pattern)  # パターンを更新
    print_debug("AttackCoreBase: Updated attack pattern stats from item: %s" % _proto.display_name)
  else:
    push_warning(
      "AttackCoreBase: Cannot update attack pattern stats, item_inst or attack_pattern is missing."
    )


func _start_cooldown():
  # シーン切り替え時は古いシーンがツリーから外れてからフレーム末に解放されるまで
  # get_tree() が null になる。その間に呼ばれてもタイマーは作れないので何もしない。
  if not is_inside_tree():
    return
  _cooling = true
  _cool_remaining = 0.0  # 退避済みの残り時間は新しいクールダウンで無効化

  # デバッグログ
  if (
    attack_pattern and attack_pattern.pattern_type == AttackPattern.PatternType.BURST_WITH_TRACKING
  ):
    print(Time.get_ticks_msec(), "[AttackCoreBase] Starting cooldown: ", cooldown_sec, " sec")

  emit_signal("core_cooldown_updated", 0.0, cooldown_sec)
  if _cool_timer:
    _cool_timer.timeout.disconnect(_on_cooldown_finished)
    _cool_timer = null
  _cool_timer = get_tree().create_timer(_effective_cooldown(), false)
  _cool_timer.timeout.connect(_on_cooldown_finished)


func _effective_cooldown() -> float:
  # プレイヤーの魔法のみ、加護によるクールタイム倍率を適用（最小1/60秒）。
  var cd := cooldown_sec
  if player_mode:
    var p = TargetService.get_player()
    if is_instance_valid(p) and "blessing_container" in p and p.blessing_container:
      cd *= float(p.blessing_container.get_attack_cooldown_mult())
    cd = maxf(cd, MIN_PLAYER_COOLDOWN)
  return cd


func _on_cooldown_finished():
  if not is_inside_tree():
    return
  # ポーズ中またはポーズフラグが立っている場合はスキップ
  if get_tree().paused or _paused:
    # ポーズ解除後に再試行
    _cool_timer = get_tree().create_timer(0.1, false)
    _cool_timer.timeout.connect(_on_cooldown_finished)
    return

  _cooling = false
  emit_signal("core_ready_to_fire")
  emit_signal("core_cooldown_updated", cooldown_sec, cooldown_sec)
  trigger()


func set_paused(state: bool) -> void:
  if _paused == state:
    return
  _paused = state

  if _paused:
    # 残り時間を退避してタイマーを停止（再開時にフルリセットすると攻撃周期がズレるため）
    if _cool_timer:
      _cool_remaining = _cool_timer.time_left
      _cool_timer.timeout.disconnect(_on_cooldown_finished)
      _cool_timer = null
  elif is_inside_tree():
    if _cooling and _cool_remaining > 0.0:
      # クールダウン途中でポーズされた場合は残り時間から再開（周期を保持）
      _cool_timer = get_tree().create_timer(_cool_remaining, false)
      _cool_timer.timeout.connect(_on_cooldown_finished)
      _cool_remaining = 0.0
    elif auto_start and not _cooling and not _firing:
      # 完全に休止していた場合のみ新規にクールダウンを開始する。
      # _firing 中（連射コルーチンが中断中）に開始すると、連射再開後の
      # _start_cooldown() と二重周期になり連射が次の攻撃周期に被るため除外。
      _start_cooldown()


func _find_bullet_parent() -> Node:
  # サービスロケーターから取得を試行
  var bullet_parent = TargetService.get_bullet_parent()
  if bullet_parent:
    return bullet_parent

  if not is_inside_tree():
    return null

  # フォールバック: 実行シーンがあればそこへ
  if get_tree().current_scene:
    return get_tree().current_scene

  # テストなどで current_scene が無いときは root へ
  return get_tree().root


func _get_last_fire_success() -> bool:
  """最後の発射が成功したかを取得（テスト用）"""
  return _last_fire_success


func get_debug_info() -> Dictionary:
  """デバッグ情報を取得"""
  return {
    "class_name": get_class(),
    "cooling": _cooling,
    "paused": _paused,
    "cooldown_sec": cooldown_sec,
    "pattern_name": attack_pattern.resource_path.get_file() if attack_pattern else "none",
    "owner": str(_owner_actor.name) if _owner_actor else "none",
    "can_fire": can_fire()
  }
