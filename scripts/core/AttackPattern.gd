# 攻撃パターンを定義するリソースクラス
extends Resource
class_name AttackPattern

enum PatternType {
  SINGLE_SHOT, RAPID_FIRE, BARRIER_BULLETS, SPIRAL, BEAM, CUSTOM, BURST_WITH_TRACKING, SHOT_ON_HIT
}  # 単発  # 連射  # 円形配置  # バリア弾（回転→直進）  # 螺旋  # ビーム  # カスタムスクリプト用  # バースト射撃（弾追跡あり）  # ヒット時に別パターン発動

enum DirectionType { FIXED, TO_PLAYER, RANDOM, CIRCLE, CUSTOM, TO_OWNER }  # 固定方向  # プレイヤー狙い  # ランダム # 円形  # カスタム計算  # オーナー狙い

enum MovementType { STRAIGHT, CURVE, ORBIT_THEN_STRAIGHT, HOMING }  # 直進  # カーブ  # 軌道→直進  # 追尾

enum SpawnPositionMode {
  OWNER_POSITION, FIXED_ABSOLUTE, RELATIVE_TO_OWNER, RELATIVE_TO_TARGET, CUSTOM  # デフォルト: オーナーの位置  # 絶対座標（ワールド座標系）  # 相対座標（オーナーからのオフセット）  # 相対座標（ターゲットからのオフセット）  # カスタムスクリプトで計算
}

# === 基本設定 ===
@export var pattern_type: PatternType = PatternType.SINGLE_SHOT
@export var bullet_scene: PackedScene
@export var target_group: String = "players"
@export var damage: int = 5
@export var bullet_range: float = 0.0  # 弾丸の射程距離 0なら無限
@export var bullet_lifetime: float = 0.0  # 弾丸の有効時間 0なら無限
## bullet_lifetime より大きい値を設定すると、弾ごとに bullet_lifetime〜この値の範囲で有効時間をランダムに決める。
## 0（または bullet_lifetime 以下）なら bullet_lifetime 固定。
@export var bullet_lifetime_max: float = 0.0
@export var auto_start: bool = true  # AttackCoreの自動発射設定
@export var penetration_count: int = 0  # 貫通回数 0=貫通なし 1以上=貫通回数 -1=無限貫通
## 加護の影響を受けない弾にする（打消の加護で消えず、時界の加護の結界で遅くも消えもしない）。
## ステージ側の弾の一斉消去（フェーズの切り替え・ボス撃破など）では、これまでどおり消える
@export var immune_to_blessings: bool = false
## 敵に接触している間ダメージを与える間隔（秒）。
## 0 = 無効で、従来どおり進入時（area_entered）に1回だけダメージを与える。
## 0より大きいときは進入時ダメージと貫通判定を行わず、この間隔でダメージを与え続ける。
@export var contact_damage_tick_sec: float = 0.0

# === 弾丸外観、動作設定 ===
@export var bullet_visual_config: BulletVisualConfig  # 弾丸の外観設定
@export var bullet_movement_config: BulletMovementConfig  # 弾丸の動作設定
@export var barrier_movement_config: BarrierBulletMovement  # バリア弾の動作設定

# === 発射設定 ===
@export var bullet_count: int = 1
@export var rapid_fire_count: int = 1
@export var rapid_fire_interval: float = 0.1
@export var burst_delay: float = 0.5  # 複数バースト間の間隔

# === バースト射撃（弾追跡あり）設定 ===
@export var burst_count: int = 3  # バースト弾数
@export var burst_interval: float = 0.05  # バースト内の連射間隔
@export var min_cooldown: float = 0.0833  # バースト間の最小クールダウン

# === ヒット時発動（SHOT_ON_HIT）設定 ===
@export_group("Shot On Hit")
@export var on_hit_pattern: AttackPattern  # ヒット時に実行するパターン
@export var on_hit_use_hit_position: bool = true  # ヒット位置から発射するか（false=弾の位置）
@export var on_hit_trigger_once: bool = true  # 弾1つにつき1回のみ発動（false=貫通時に毎回発動）

# === 発射位置設定 ===
@export_group("Spawn Position")
@export var spawn_position_mode: SpawnPositionMode = SpawnPositionMode.OWNER_POSITION
@export var spawn_position_offset: Vector2 = Vector2.ZERO  # 固定座標またはオフセット
@export var spawn_positions_multi: Array[Vector2] = []  # 複数位置（空なら単一位置を使用）

# === 方向設定 ===
@export var direction_type: DirectionType = DirectionType.TO_PLAYER
@export var base_direction: Vector2 = Vector2.DOWN
@export var angle_spread: float = 0.0  # 扇状に広がる角度（度）
@export var angle_offset: float = 0.0  # 基準角度からのオフセット
## 連射（RAPID_FIRE）で、angle_spread の範囲を1発ずつ掃くように撃つ（FIXED 以外の向きでも）。
## 基準の向きは撃ち始めに決める（TO_PLAYER なら撃ち始めのプレイヤーの位置を中心に掃く）。
## FIXED は従来どおり、この設定がなくても掃く
@export var sweep_spread: bool = false

# === 円形配置設定 ===
@export var circle_radius: float = 100.0
@export var rotation_speed: float = 90.0  # 度/秒
@export var rotation_duration: float = 3.0

# === 軌道設定 ===
@export var movement_type: MovementType = MovementType.STRAIGHT
@export var bullet_speed: float = 200.0
@export var curve_strength: float = 0.0
@export var orbit_radius: float = 50.0

# === ビーム設定 ===
@export var beam_duration: float = 1.0
@export var beam_scene: PackedScene
@export var continuous_damage: bool = false  # ビームが持続的にダメージを与えるかどうか
@export var beam_visual_config: BeamVisualConfig  # ビーム外観設定
@export var beam_direction_override: Vector2 = Vector2.ZERO  # ビーム方向の上書き（ZERO時は direction_type を使用）
@export var beam_offset: Vector2 = Vector2(0, 50)  # ビームのオフセット位置

# === カスタム設定 ===
@export var custom_script: GDScript  # カスタム動作用
@export var custom_parameters: Dictionary = {}  # カスタムパラメータ

# === 複合パターン設定 ===
@export var pattern_layers: Array[AttackPattern] = []  # 複数パターンの組み合わせ
@export var layer_delays: Array[float] = []  # 各レイヤーの発動遅延

# === 警告設定 ===
@export var warning_configs: Array[AttackWarningConfig] = []  # 複数の警告設定（空の場合は警告なし）

# === 弾丸の存続設定 ===
@export_group("Bullet Persistence")
@export var persist_offscreen: bool = false  # 画面外でも消えない
@export var max_offscreen_distance: float = 2000.0  # 画面から最大2000pxまで（安全リミット）
@export var forced_lifetime: float = 30.0  # 強制削除までの時間（デフォルト30秒）

# === 追尾設定（エンチャント「追尾」用） ===
# 角速度を直接指定せず「旋回半径（曲率）」で定義する。
# 角速度 ω = 弾速 / 旋回半径 なので、同じ設定なら弾速が違っても
# 「一定距離を飛ぶ間に補正できる横ズレ量」が揃う。
# 旋回半径 r = homing_distance^2 / (2 * homing_correction_px)
@export_group("Homing")
## 追尾区間（homing_distance）を飛ぶ間に補正できる横ズレ量（px）。0 = 追尾なし。
@export var homing_correction_px: float = 0.0
## 追尾が有効な飛行距離（px）。秒ではなく距離で切ることで弾速差の影響を受けない。
## 追尾開始（homing_start_distance を飛んだ時点）から数える。
@export var homing_distance: float = 800.0
## 発射後、追尾を始めるまでに直進する距離（px）。ロックもこの時点で行う。
@export var homing_start_distance: float = 100.0
## ロック対象を進行方向から何度以内に絞るか（度）。真横・後方の敵を掴まないようにする。
@export var homing_lock_angle_deg: float = 60.0
## 角速度の上限（度/秒）。低速弾で旋回が過剰にならないようにする安全弁。
@export var homing_max_turn_rate_deg: float = 180.0
## ロック中の敵が消えたときに再ロックするか。false なら以後は直進する。
@export var homing_relock_on_target_lost: bool = true
@export_group("")


# パターンの基本方向を計算
func calculate_base_direction(
  from_pos: Vector2,
  target_pos: Vector2,
  _rear_firing: bool = false,
  spawn_pos: Vector2 = Vector2.ZERO
) -> Vector2:
  match direction_type:
    DirectionType.FIXED:
      if _rear_firing:
        return -base_direction.normalized()
      return base_direction.normalized()

      # カスタムスクリプトで計算
    DirectionType.TO_PLAYER:
      if !pattern_type == PatternType.BEAM:
        return (target_pos - from_pos).normalized()
      else:
        print("Beam attack calculating direction with offset: ", beam_offset)
        return (target_pos - beam_offset - from_pos).normalized()

    DirectionType.TO_OWNER:
      # 弾の生成位置からオーナー位置に向かう方向
      if spawn_pos != Vector2.ZERO and spawn_pos != from_pos:
        return (from_pos - spawn_pos).normalized()
      # spawn_posがowner位置と同じ場合はbase_directionにフォールバック
      if _rear_firing:
        return -base_direction.normalized()
      return base_direction.normalized()

      # カスタムスクリプトで計算
    DirectionType.RANDOM:
      if _rear_firing:
        return -base_direction.normalized()
      return base_direction.normalized()

      # カスタムスクリプトで計算
    DirectionType.CUSTOM:
      # カスタムスクリプトで計算
      if custom_script and custom_script.has_method("calculate_direction"):
        return custom_script.calculate_direction(from_pos, target_pos, custom_parameters)
      if _rear_firing:
        return -base_direction.normalized()
      return base_direction.normalized()
    _:
      if _rear_firing:
        return -base_direction.normalized()
      return base_direction.normalized()


# 円形配置での個別弾の方向を計算
func calculate_circle_direction(index: int, total_count: int, base_dir: Vector2) -> Vector2:
  var angle_step = TAU / max(total_count, 1)
  var angle = angle_step * index + deg_to_rad(angle_offset)
  return base_dir.rotated(angle)


# 扇状配置での個別弾の方向を計算
func calculate_spread_direction(index: int, total_count: int, base_dir: Vector2) -> Vector2:
  if total_count <= 1:
    return base_dir
  var spread_rad = deg_to_rad(angle_spread)
  var step = spread_rad / (total_count - 1)
  var angle = -spread_rad * 0.5 + step * index + deg_to_rad(angle_offset)
  return base_dir.rotated(angle)


# 不等間隔扇状配置での個別弾の方向を計算（RANDOMタイプ用）
func calculate_random_spread_direction(base_dir: Vector2) -> Vector2:
  # angle_spreadが設定されていない場合は通常のランダム
  if angle_spread <= 0.0:
    return Vector2.from_angle(randf() * TAU)

  # 扇状範囲内でランダムな角度を生成
  var spread_rad = deg_to_rad(angle_spread)
  var random_angle = randf_range(-spread_rad * 0.5, spread_rad * 0.5)
  var total_angle = random_angle + deg_to_rad(angle_offset)

  return base_dir.rotated(total_angle)


# 弾1発ぶんの有効時間を決める（bullet_lifetime_max が設定されていれば範囲内でランダム）
func roll_bullet_lifetime() -> float:
  if bullet_lifetime_max > bullet_lifetime:
    return randf_range(bullet_lifetime, bullet_lifetime_max)
  return bullet_lifetime


# パターンが複合型かどうか
func is_composite_pattern() -> bool:
  return pattern_layers.size() > 0


# 発射位置を計算
func calculate_spawn_position(
  owner_pos: Vector2, target_pos: Vector2, bullet_index: int = 0
) -> Vector2:
  match spawn_position_mode:
    SpawnPositionMode.OWNER_POSITION:
      # デフォルト: オーナーの位置
      return owner_pos

    SpawnPositionMode.FIXED_ABSOLUTE:
      # 絶対座標（ワールド座標系）
      if spawn_positions_multi.size() > 0:
        # 複数位置が設定されている場合はインデックスで選択
        var idx = bullet_index % spawn_positions_multi.size()
        return spawn_positions_multi[idx]
      # 単一位置の場合
      return spawn_position_offset

    SpawnPositionMode.RELATIVE_TO_OWNER:
      # 相対座標（オーナーからのオフセット）
      if spawn_positions_multi.size() > 0:
        # 複数位置が設定されている場合はインデックスで選択
        var idx = bullet_index % spawn_positions_multi.size()
        return owner_pos + spawn_positions_multi[idx]
      # 単一位置の場合
      return owner_pos + spawn_position_offset

    SpawnPositionMode.RELATIVE_TO_TARGET:
      # 相対座標（ターゲットからのオフセット）
      if spawn_positions_multi.size() > 0:
        # 複数位置が設定されている場合はインデックスで選択
        var idx = bullet_index % spawn_positions_multi.size()
        return target_pos + spawn_positions_multi[idx]
      # 単一位置の場合
      return target_pos + spawn_position_offset

    SpawnPositionMode.CUSTOM:
      # カスタムスクリプトで計算
      if custom_script and custom_script.has_method("calculate_spawn_position"):
        return custom_script.calculate_spawn_position(
          owner_pos, target_pos, bullet_index, custom_parameters
        )
      # カスタムスクリプトがない場合はオーナー位置にフォールバック
      return owner_pos

    _:
      # 未知のモードの場合はオーナー位置にフォールバック
      return owner_pos
