extends CharacterBody3D

# =========================================================
# ENEMY_ARRIÈRE — Ennemi de renfort
# =========================================================
# Apparaît 1-2s après la mort d'Enemy Avant.
# Court très vite à la position d'avant, tir cover 5s,
# puis avance vers le joueur en tirant.

# =========================================================
# NODES
# =========================================================

var anim_player: AnimationPlayer = null
@onready var gun_sound = $ShootSound if has_node("ShootSound") else null

# =========================================================
# GUN TIP
# =========================================================

var gun_tip_offset := Vector3(0.3, 1.2, -0.8)

# =========================================================
# SCENES
# =========================================================

var bullet_scene = preload("res://Bullet.tscn")
var impact_scene = preload("res://Impact.tscn")
var hit_effect_scene = preload("res://HitEffect.tscn")
var bullet_impact_scene = preload("res://BulletImpact.tscn")

# =========================================================
# STATS
# =========================================================

var speed := 2.5
var run_speed := 6.0
var rush_speed := 8.0
var detection_range := 80.0
var attack_range := 45.0
var damage := 12.0
var gravity := 20.0

# =========================================================
# ÉTAT INTERNE
# =========================================================

var player: CharacterBody3D
var health := 100
var max_health := 100
var ammo := 30
var max_ammo := 30
var fire_rate := 0.25
var is_dead := false
var current_anim := ""
var initial_position := Vector3.ZERO

# =========================================================
# VARIANT
# =========================================================

@export var variant_id := 0

# =========================================================
# ACTIVATION — en attente jusqu'à ce qu'Enemy Avant meure
# =========================================================

var is_activated := false
var activation_delay := 0.0
var activation_timer := 0.0
var target_rush_position := Vector3.ZERO

# =========================================================
# TIMERS
# =========================================================

var can_shoot := true
var fire_cooldown := 0.0
var reload_timer := 0.0
var is_reloading := false
var death_timer := 0.0
var corpse_duration := 20.0
var respawn_delay := 10.0
var has_respawned := false

# =========================================================
# AI DIRECTOR
# =========================================================

var ai_director = null
var reaction_timer := 0.0
var reaction_delay := 0.5

# =========================================================
# PERCEPTION
# =========================================================

var can_see_target := false
var last_known_position := Vector3.ZERO
var time_since_seen := 999.0
var distance_to_target := 999.0
var has_ever_seen_player := false
var perception_timer := 0.0
var perception_interval := 0.15

# =========================================================
# BEHAVIOR TREE
# =========================================================

enum BTState {
	WAITING,
	RUSH_TO_POSITION,
	COVER_FIRE,
	ADVANCE_SHOOT,
	DEAD
}

var bt_state := BTState.WAITING
var state_timer := 0.0
var state_change_cooldown := 0.0
var cover_fire_duration := 5.0
var cover_timer := 0.0

# =========================================================
# SMOOTH MOVEMENT
# =========================================================

var velocity_smoothing := 8.0
var rotation_speed := 5.0
var target_rotation_y := 0.0

# =========================================================
# ANIMATIONS
# =========================================================

var anim_idle := ""
var anim_walk := ""
var anim_run := ""
var anim_shoot := ""
var anim_shoot_walk := ""
var anim_reload := ""
var anim_die := ""
var anim_crouch := ""
var all_anims: PackedStringArray = []

# =========================================================
# BLOOD
# =========================================================

var _blood_material: StandardMaterial3D = null

# =========================================================
# READY
# =========================================================

func _ready():
	_init_animation_player()
	_assign_variant_animations()
	find_player()
	add_to_group("enemies")
	add_to_group("enemy_target")

	initial_position = global_position

	_snap_to_ground()
	_find_ai_director()
	_init_blood_material()

	if anim_player:
		_ensure_animations_loop()

	# Caché au départ — attend le signal d'Enemy Avant
	visible = false
	set_physics_process(false)
	_play_anim("idle", anim_idle)

# =========================================================
# SIGNAL depuis Enemy Avant
# =========================================================

func on_avant_killed(avant_position: Vector3):
	if is_activated or is_dead:
		return
	target_rush_position = avant_position
	activation_delay = randf_range(1.0, 2.0)
	activation_timer = 0.0
	is_activated = true
	visible = true
	set_physics_process(true)
	bt_state = BTState.RUSH_TO_POSITION
	state_timer = 0.0

# =========================================================
# VARIANT ANIMATIONS
# =========================================================

func _assign_variant_animations():
	if not anim_player:
		return
	all_anims = anim_player.get_animation_list()

	match variant_id:
		0:
			anim_idle = _find_anim(["Armature.006|mixamo"])
			anim_walk = _find_anim(["Armature.006|mixamo"])
			anim_run = _find_anim(["Armature.008|mixamo"])
			anim_shoot = _find_anim(["tir debout"])
			anim_shoot_walk = _find_anim(["effet de balle marche"])
			anim_reload = _find_anim(["recharge"])
			anim_die = _find_anim(["die1"])
			anim_crouch = _find_anim(["tir+cover"])
		1:
			anim_idle = _find_anim(["Armature.008|mixamo"])
			anim_walk = _find_anim(["Armature.008|mixamo"])
			anim_run = _find_anim(["Armature.006|mixamo"])
			anim_shoot = _find_anim(["tir avanc"])
			anim_shoot_walk = _find_anim(["effet de balle marche"])
			anim_reload = _find_anim(["recharge run"])
			anim_die = _find_anim_exact("die")
			anim_crouch = _find_anim(["tir+cover"])
		_, 2:
			anim_idle = _find_anim(["Armature.006|mixamo"])
			anim_walk = _find_anim(["Armature.008|mixamo"])
			anim_run = _find_anim(["Armature.006|mixamo"])
			anim_shoot = _find_anim(["effet de balles"])
			anim_shoot_walk = _find_anim(["tir avanc"])
			anim_reload = _find_anim(["recharge"])
			anim_die = _find_anim(["die1"])
			anim_crouch = _find_anim(["tir+cover"])

# =========================================================
# PHYSICS PROCESS
# =========================================================

func _physics_process(delta):
	_update_timers(delta)

	if not is_activated:
		return

	# Délai avant activation
	if activation_timer < activation_delay:
		activation_timer += delta
		return

	if is_dead:
		velocity = Vector3.ZERO
		death_timer += delta
		if not has_respawned and death_timer >= respawn_delay:
			_respawn()
		return

	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0

	if not player:
		find_player()

	perception_timer += delta
	if perception_timer >= perception_interval:
		perception_timer = 0.0
		_perceive()

	_decide()
	_act(delta)
	_apply_smooth_rotation(delta)
	move_and_slide()

# =========================================================
# TIMERS
# =========================================================

func _update_timers(delta):
	if fire_cooldown > 0:
		fire_cooldown -= delta
		if fire_cooldown <= 0:
			can_shoot = true

	if is_reloading:
		reload_timer -= delta
		if reload_timer <= 0:
			is_reloading = false
			ammo = max_ammo

	state_timer += delta

	if state_change_cooldown > 0:
		state_change_cooldown -= delta

	if can_see_target and reaction_timer < reaction_delay + 1.0:
		reaction_timer += delta
	if not can_see_target:
		reaction_timer = 0.0

# =========================================================
# PERCEVOIR
# =========================================================

func _perceive():
	if not player or not is_instance_valid(player):
		can_see_target = false
		distance_to_target = 999.0
		return

	distance_to_target = global_position.distance_to(player.global_position)

	var sees_now = _check_line_of_sight()
	if sees_now:
		can_see_target = true
		last_known_position = player.global_position
		time_since_seen = 0.0
		has_ever_seen_player = true
	else:
		can_see_target = false
		time_since_seen += perception_interval

# =========================================================
# DÉCIDER
# =========================================================

func _decide():
	match bt_state:
		BTState.DEAD, BTState.WAITING:
			return
		BTState.RUSH_TO_POSITION:
			if _arrived_at(target_rush_position, 2.5):
				_transition_to(BTState.COVER_FIRE)
		BTState.COVER_FIRE:
			cover_timer += 0.0  # Incrémenté dans _act
			if cover_timer >= cover_fire_duration:
				_transition_to(BTState.ADVANCE_SHOOT)
		BTState.ADVANCE_SHOOT:
			pass

func _transition_to(new_state: BTState):
	if state_change_cooldown > 0:
		return
	state_change_cooldown = 0.3
	bt_state = new_state
	state_timer = 0.0

	match new_state:
		BTState.COVER_FIRE:
			cover_timer = 0.0

# =========================================================
# AGIR
# =========================================================

func _act(delta):
	match bt_state:
		BTState.WAITING:
			pass
		BTState.RUSH_TO_POSITION:
			_act_rush(delta)
		BTState.COVER_FIRE:
			_act_cover_fire(delta)
		BTState.ADVANCE_SHOOT:
			_act_advance_shoot(delta)

func _act_rush(delta):
	# Court très vite vers la position d'Enemy Avant en tirant
	_move_toward(target_rush_position, rush_speed, delta)

	if can_see_target:
		_face_player()
		if can_shoot and not is_reloading:
			_try_shoot()
		_play_anim("shoot_walk", anim_shoot_walk)
	else:
		_face_direction_of_movement()
		_play_anim("run", anim_run)

func _act_cover_fire(delta):
	_face_player()
	_smooth_stop(delta)
	cover_timer += delta
	_play_anim("crouch", anim_crouch)
	if can_see_target and can_shoot and not is_reloading:
		_try_shoot()

func _act_advance_shoot(delta):
	_face_player()
	if can_see_target and player:
		_move_toward(player.global_position, run_speed, delta)
		if can_shoot and not is_reloading:
			_try_shoot()
			_play_anim("shoot_walk", anim_shoot_walk)
		else:
			_play_anim("run", anim_run)
	else:
		_move_toward(last_known_position, run_speed, delta)
		_play_anim("run", anim_run)

# =========================================================
# MOUVEMENT
# =========================================================

func _move_toward(target: Vector3, spd: float, delta: float):
	var direction = (target - global_position)
	direction.y = 0
	if direction.length() < 0.3:
		_smooth_stop(delta)
		return
	direction = direction.normalized()
	var target_vx = direction.x * spd
	var target_vz = direction.z * spd
	var t = clamp(velocity_smoothing * delta, 0.0, 1.0)
	velocity.x = lerp(velocity.x, target_vx, t)
	velocity.z = lerp(velocity.z, target_vz, t)

func _smooth_stop(delta):
	var t = clamp(velocity_smoothing * delta, 0.0, 1.0)
	velocity.x = lerp(velocity.x, 0.0, t)
	velocity.z = lerp(velocity.z, 0.0, t)

func _arrived_at(pos: Vector3, threshold: float) -> bool:
	return Vector2(global_position.x, global_position.z).distance_to(Vector2(pos.x, pos.z)) < threshold

# =========================================================
# ROTATION
# =========================================================

func _apply_smooth_rotation(delta):
	var current_y = rotation.y
	var diff = wrapf(target_rotation_y - current_y, -PI, PI)
	rotation.y += diff * rotation_speed * delta

func _face_player():
	if not player or not is_instance_valid(player):
		return
	var dir = (player.global_position - global_position)
	dir.y = 0
	if dir.length_squared() > 0.001:
		target_rotation_y = atan2(dir.x, dir.z)

func _face_direction_of_movement():
	var horizontal = Vector3(velocity.x, 0, velocity.z)
	if horizontal.length_squared() > 0.1:
		target_rotation_y = atan2(horizontal.x, horizontal.z)

# =========================================================
# PERCEPTION
# =========================================================

func _check_line_of_sight() -> bool:
	if not player or not is_instance_valid(player) or not player.is_inside_tree():
		return false
	var dist = global_position.distance_to(player.global_position)
	if dist > detection_range:
		return false
	if dist < 8.0:
		return true
	var space_state = get_world_3d().direct_space_state
	var ray_start = global_position + Vector3(0, 1.5, 0)
	var ray_end = player.global_position + Vector3(0, 1.5, 0)
	var query = PhysicsRayQueryParameters3D.create(ray_start, ray_end)
	query.exclude = [self]
	var result = space_state.intersect_ray(query)
	return result and result.collider == player

# =========================================================
# TIR
# =========================================================

func _try_shoot():
	if not can_shoot or ammo <= 0 or is_dead or is_reloading:
		return
	if not player or not is_instance_valid(player) or not player.is_inside_tree():
		return
	if reaction_timer < reaction_delay:
		return

	can_shoot = false
	var actual_fire_rate = fire_rate
	if ai_director:
		actual_fire_rate = ai_director.get_enemy_fire_rate()
	fire_cooldown = actual_fire_rate
	ammo -= 1

	if gun_sound and gun_sound.stream:
		gun_sound.pitch_scale = randf_range(0.95, 1.05)
		if gun_sound.playing:
			gun_sound.stop()
		gun_sound.play()

	_fire_bullet()

	if ammo <= 0:
		is_reloading = true
		reload_timer = 2.5
		if anim_player and anim_reload != "":
			anim_player.play(anim_reload)

func _fire_bullet():
	if bullet_scene == null or not is_inside_tree() or not get_tree():
		return
	if not player or not is_instance_valid(player):
		return

	var spawn_pos = global_position + global_transform.basis * gun_tip_offset
	var target_pos = player.global_position + Vector3(0, 1.2, 0)

	var spread := 0.03
	if ai_director:
		var accuracy = ai_director.get_enemy_accuracy()
		spread = 0.06 * (1.0 - accuracy)
	target_pos += Vector3(
		randf_range(-spread, spread),
		randf_range(-spread, spread),
		randf_range(-spread, spread)
	) * global_position.distance_to(target_pos)

	var direction = (target_pos - spawn_pos).normalized()

	var bullet = bullet_scene.instantiate()
	bullet.direction = direction
	bullet.set_meta("fired_by_enemy", true)
	call_deferred("_add_bullet", bullet, spawn_pos, direction)

	var space_state = get_world_3d().direct_space_state
	var ray_end = spawn_pos + direction * 500.0
	var query = PhysicsRayQueryParameters3D.create(spawn_pos, ray_end)
	query.exclude = [self]
	var result = space_state.intersect_ray(query)

	if result:
		var collider = result.collider
		if collider != null and collider == player and collider.has_method("take_damage"):
			var actual_damage = damage
			if ai_director:
				actual_damage = ai_director.get_enemy_damage()
			collider.take_damage(actual_damage)
			if ai_director:
				ai_director.register_player_damage()

func _add_bullet(bullet, spawn_pos: Vector3, direction: Vector3):
	if is_inside_tree() and get_tree():
		get_tree().current_scene.add_child(bullet)
		bullet.global_position = spawn_pos
		bullet.look_at(spawn_pos + direction, Vector3.UP)

# =========================================================
# ANIMATIONS
# =========================================================

func _play_anim(tag: String, a_name: String):
	if not anim_player or is_dead:
		return
	if a_name == "":
		if all_anims.size() > 0:
			a_name = all_anims[0]
		else:
			return
	if not anim_player.has_animation(a_name):
		var found := false
		for lib_anim in anim_player.get_animation_list():
			if lib_anim == a_name or lib_anim.ends_with("/" + a_name) or lib_anim.to_lower().contains(a_name.to_lower()):
				a_name = lib_anim
				found = true
				break
		if not found:
			return
	if current_anim == tag and anim_player.is_playing():
		return
	anim_player.play(a_name)
	anim_player.speed_scale = 1.0
	current_anim = tag

# =========================================================
# DÉGÂTS ET MORT
# =========================================================

func take_damage(amount):
	if is_dead:
		return
	health -= amount
	if ai_director:
		ai_director.register_hit()
	if is_inside_tree() and get_tree():
		_spawn_blood_splatter()
	if health <= 0:
		die()

func die():
	if is_dead:
		return
	is_dead = true
	bt_state = BTState.DEAD
	death_timer = 0.0
	has_respawned = false
	if ai_director:
		ai_director.register_kill()
	velocity = Vector3.ZERO
	current_anim = ""
	if anim_player and anim_die != "":
		var die_res = _get_animation_resource(anim_die)
		if die_res:
			die_res.loop_mode = Animation.LOOP_NONE
		anim_player.stop()
		anim_player.play(anim_die)
		anim_player.speed_scale = 1.0

# =========================================================
# RESPAWN
# =========================================================

func _respawn():
	has_respawned = true
	is_dead = false
	is_activated = false
	bt_state = BTState.WAITING
	health = max_health
	ammo = max_ammo
	is_reloading = false
	current_anim = ""
	state_timer = 0.0
	state_change_cooldown = 0.0
	can_shoot = true
	fire_cooldown = 0.0
	cover_timer = 0.0
	has_ever_seen_player = false
	time_since_seen = 999.0

	global_position = initial_position
	_snap_to_ground()
	visible = false
	set_physics_process(false)

	if anim_player:
		anim_player.stop()

# =========================================================
# BLOOD
# =========================================================

func _init_blood_material():
	_blood_material = StandardMaterial3D.new()
	_blood_material.albedo_color = Color(0.7, 0.0, 0.0, 0.85)
	_blood_material.emission_enabled = true
	_blood_material.emission = Color(0.5, 0.0, 0.0, 1)
	_blood_material.emission_energy_multiplier = 2.0
	_blood_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_blood_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED

func _spawn_blood_splatter():
	if not is_inside_tree() or not get_tree():
		return
	for i in range(2):
		var blood = MeshInstance3D.new()
		var quad = QuadMesh.new()
		quad.size = Vector2(0.2, 0.2)
		blood.mesh = quad
		blood.material_override = _blood_material
		get_tree().current_scene.add_child(blood)
		blood.global_position = global_position + Vector3(
			randf_range(-0.4, 0.4),
			randf_range(0.8, 1.8),
			randf_range(-0.4, 0.4)
		)
		var tween = get_tree().create_tween()
		tween.tween_property(blood, "scale", Vector3.ZERO, 1.2).set_delay(0.3)
		tween.tween_callback(blood.queue_free)

# =========================================================
# UTILITAIRES
# =========================================================

func find_player():
	var players = get_tree().get_nodes_in_group("player")
	if players.size() > 0:
		player = players[0]

func _find_ai_director():
	var directors = get_tree().get_nodes_in_group("ai_director")
	if directors.size() > 0:
		ai_director = directors[0]
		reaction_delay = ai_director.get_enemy_reaction_time()

func _snap_to_ground():
	var space_state = get_world_3d().direct_space_state
	var ray_start = global_position + Vector3(0, 5.0, 0)
	var ray_end = global_position + Vector3(0, -50.0, 0)
	var query = PhysicsRayQueryParameters3D.create(ray_start, ray_end)
	query.exclude = [self]
	query.collision_mask = 1
	var result = space_state.intersect_ray(query)
	if result:
		global_position.y = result.position.y

func _init_animation_player():
	var best_anim_player: AnimationPlayer = null
	var best_count := 0
	var all_players = _find_all_animation_players(self)
	for ap in all_players:
		var count = ap.get_animation_list().size()
		if count > best_count:
			best_count = count
			best_anim_player = ap
	if best_anim_player:
		anim_player = best_anim_player
	elif has_node("AnimationPlayer"):
		anim_player = $AnimationPlayer

func _find_all_animation_players(node: Node) -> Array:
	var result := []
	if node is AnimationPlayer:
		result.append(node)
	for child in node.get_children():
		result.append_array(_find_all_animation_players(child))
	return result

func _find_anim_exact(search_name: String) -> String:
	for a in all_anims:
		var a_clean = a
		if "/" in a:
			a_clean = a.substr(a.rfind("/") + 1)
		if a_clean.strip_edges().to_lower() == search_name.strip_edges().to_lower():
			return a
	return _find_anim([search_name])

func _find_anim(candidates: Array) -> String:
	for anim_name in candidates:
		for a in all_anims:
			var a_lower = a.to_lower()
			var search_lower = anim_name.to_lower()
			if a_lower.contains(search_lower):
				return a
			if "/" in a:
				var after_slash = a.substr(a.find("/") + 1)
				if after_slash.to_lower().contains(search_lower):
					return a
	if all_anims.size() > 0:
		return all_anims[0]
	return ""

func _ensure_animations_loop():
	if not anim_player:
		return
	var loop_anims = [anim_idle, anim_walk, anim_run, anim_crouch, anim_shoot, anim_shoot_walk]
	for a_name in loop_anims:
		if a_name == "":
			continue
		var anim = _get_animation_resource(a_name)
		if anim:
			anim.loop_mode = Animation.LOOP_LINEAR
	var no_loop_anims = [anim_die, anim_reload]
	for a_name in no_loop_anims:
		if a_name == "":
			continue
		var anim = _get_animation_resource(a_name)
		if anim:
			anim.loop_mode = Animation.LOOP_NONE

func _get_animation_resource(a_name: String) -> Animation:
	if not anim_player:
		return null
	var libs = anim_player.get_animation_library_list()
	for lib_name in libs:
		var lib = anim_player.get_animation_library(lib_name)
		var prefix = lib_name + "/" if lib_name != "" else ""
		var local_name = a_name.replace(prefix, "")
		if lib.has_animation(local_name):
			return lib.get_animation(local_name)
	if anim_player.has_animation(a_name):
		return anim_player.get_animation(a_name)
	return null

func get_health():
	return health

func get_ammo():
	return ammo
