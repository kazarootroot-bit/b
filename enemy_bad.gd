extends CharacterBody3D

# =========================================================
# ENEMY_BAD — IA réaliste avec Behavior Tree
# =========================================================
# Défend sa position, cover fire, melee si joueur proche,
# tir strafing si joueur dépasse, cadavre 20s, respawn 10s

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
var run_speed := 4.5
var strafe_speed := 3.0
var detection_range := 80.0
var attack_range := 45.0
var melee_range := 3.5
var melee_damage := 25.0
var damage := 12.0
var gravity := 20.0

# =========================================================
# ÉTAT INTERNE
# =========================================================

var player: CharacterBody3D
var health := 120
var max_health := 120
var ammo := 30
var max_ammo := 30
var fire_rate := 0.3
var is_dead := false
var current_anim := ""
var enemy_id := 0
var initial_position := Vector3.ZERO

# =========================================================
# VARIANT — pour diversifier les animations
# =========================================================

@export var variant_id := 0

# =========================================================
# TIMERS (AUCUN await)
# =========================================================

var can_shoot := true
var fire_cooldown := 0.0
var reload_timer := 0.0
var is_reloading := false
var death_timer := 0.0
var corpse_duration := 20.0
var respawn_delay := 10.0
var has_respawned := false
var melee_cooldown := 0.0
var melee_rate := 1.0

# =========================================================
# AI DIRECTOR LINK
# =========================================================

var ai_director = null
var reaction_timer := 0.0
var reaction_delay := 0.8

# =========================================================
# PERCEPTION — throttled pour performance
# =========================================================

var can_see_target := false
var last_known_position := Vector3.ZERO
var time_since_seen := 999.0
var distance_to_target := 999.0
var has_ever_seen_player := false
var perception_timer := 0.0
var perception_interval := 0.15
var player_behind_me := false

# =========================================================
# BEHAVIOR TREE — états
# =========================================================

enum BTState {
	PATROL,
	INVESTIGATE,
	DEFEND_POSITION,
	COVER_FIRE,
	MELEE_ATTACK,
	STRAFE_SHOOT,
	DEAD
}

var bt_state := BTState.DEFEND_POSITION
var state_timer := 0.0
var state_change_cooldown := 0.0

# =========================================================
# PATROL
# =========================================================

var patrol_points: Array[Vector3] = []
var current_patrol_index := 0
var patrol_wait_timer := 0.0
var patrol_wait_time := 8.0
var patrol_radius := 8.0

# =========================================================
# STRAFE
# =========================================================

var strafe_direction := 1.0
var strafe_timer := 0.0
var strafe_change_interval := 1.5

# =========================================================
# COVER
# =========================================================

var cover_timer := 0.0
var cover_duration := 4.0

# =========================================================
# SMOOTH MOVEMENT
# =========================================================

var velocity_smoothing := 8.0
var rotation_speed := 4.0
var target_rotation_y := 0.0

# =========================================================
# ANIMATION MAPPING — par variant
# =========================================================

var anim_idle := ""
var anim_walk := ""
var anim_run := ""
var anim_shoot := ""
var anim_shoot_walk := ""
var anim_reload := ""
var anim_die := ""
var anim_crouch := ""
var anim_melee := ""
var anim_grenade := ""
var all_anims: PackedStringArray = []

# =========================================================
# BLOOD POOL — pré-alloué pour performance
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

	enemy_id = hash(str(global_position) + str(variant_id))
	initial_position = global_position

	_snap_to_ground()
	_generate_patrol_points()
	_find_ai_director()
	_init_blood_material()

	if anim_player:
		_ensure_animations_loop()

	_play_anim("idle", anim_idle)

# =========================================================
# VARIANT ANIMATIONS — chaque ennemi a des anims uniques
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
			anim_melee = _find_anim(["corps"])
			anim_grenade = _find_anim(["grenade"])
		1:
			anim_idle = _find_anim(["Armature.008|mixamo"])
			anim_walk = _find_anim(["Armature.008|mixamo"])
			anim_run = _find_anim(["Armature.006|mixamo"])
			anim_shoot = _find_anim(["tir avanc"])
			anim_shoot_walk = _find_anim(["effet de balle marche"])
			anim_reload = _find_anim(["recharge run"])
			anim_die = _find_anim_exact("die")
			anim_crouch = _find_anim(["tir+cover"])
			anim_melee = _find_anim(["corps"])
			anim_grenade = _find_anim(["grenade"])
		2:
			anim_idle = _find_anim(["Armature.006|mixamo"])
			anim_walk = _find_anim(["Armature.008|mixamo"])
			anim_run = _find_anim(["Armature.006|mixamo"])
			anim_shoot = _find_anim(["effet de balles"])
			anim_shoot_walk = _find_anim(["tir avanc"])
			anim_reload = _find_anim(["recharge"])
			anim_die = _find_anim(["die1"])
			anim_crouch = _find_anim(["tir+cover"])
			anim_melee = _find_anim(["corps"])
			anim_grenade = _find_anim(["grenade"])
		3, _:
			anim_idle = _find_anim(["Armature.008|mixamo"])
			anim_walk = _find_anim(["Armature.006|mixamo"])
			anim_run = _find_anim(["Armature.008|mixamo"])
			anim_shoot = _find_anim(["tir debout"])
			anim_shoot_walk = _find_anim(["tir avanc"])
			anim_reload = _find_anim(["recharge run"])
			anim_die = _find_anim_exact("die")
			anim_crouch = _find_anim(["tir+cover"])
			anim_melee = _find_anim(["corps"])
			anim_grenade = _find_anim(["grenade"])

# =========================================================
# PHYSICS PROCESS — BEHAVIOR TREE TICK
# =========================================================

func _physics_process(delta):
	_update_timers(delta)

	if is_dead:
		velocity = Vector3.ZERO
		death_timer += delta
		# Respawn après 10s, corps visible 20s
		if not has_respawned and death_timer >= respawn_delay:
			_respawn()
		if death_timer >= corpse_duration:
			# Cadavre expiré, rendre invisible brièvement
			visible = true
		return

	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0

	if not player:
		find_player()

	# Perception throttlée
	perception_timer += delta
	if perception_timer >= perception_interval:
		perception_timer = 0.0
		_perceive(delta)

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

	if melee_cooldown > 0:
		melee_cooldown -= delta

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
# PERCEVOIR — throttlé à perception_interval
# =========================================================

func _perceive(_delta):
	if not player or not is_instance_valid(player):
		can_see_target = false
		distance_to_target = 999.0
		return

	distance_to_target = global_position.distance_to(player.global_position)

	# Vérifier si le joueur est derrière nous
	var forward = -global_transform.basis.z.normalized()
	var to_player = (player.global_position - global_position).normalized()
	to_player.y = 0
	forward.y = 0
	player_behind_me = forward.dot(to_player) < -0.2

	var sees_now = _check_line_of_sight()

	if sees_now:
		can_see_target = true
		last_known_position = player.global_position
		time_since_seen = 0.0
		has_ever_seen_player = true
		if ai_director:
			ai_director.alert_squad(player.global_position, self)
	else:
		can_see_target = false
		time_since_seen += perception_interval

# =========================================================
# DÉCIDER
# =========================================================

func _decide():
	match bt_state:
		BTState.DEAD:
			return
		BTState.PATROL:
			if can_see_target:
				_transition_to(BTState.DEFEND_POSITION)
		BTState.INVESTIGATE:
			if can_see_target:
				_transition_to(BTState.DEFEND_POSITION)
			elif _arrived_at(last_known_position, 3.0):
				_transition_to(BTState.PATROL)
		BTState.DEFEND_POSITION:
			if distance_to_target <= melee_range and can_see_target:
				_transition_to(BTState.MELEE_ATTACK)
			elif player_behind_me and can_see_target:
				_transition_to(BTState.STRAFE_SHOOT)
			elif not can_see_target and time_since_seen > 10.0:
				_transition_to(BTState.INVESTIGATE)
		BTState.COVER_FIRE:
			if distance_to_target <= melee_range and can_see_target:
				_transition_to(BTState.MELEE_ATTACK)
			elif cover_timer >= cover_duration:
				cover_timer = 0.0
				_transition_to(BTState.DEFEND_POSITION)
		BTState.MELEE_ATTACK:
			if distance_to_target > melee_range * 1.5:
				if player_behind_me:
					_transition_to(BTState.STRAFE_SHOOT)
				else:
					_transition_to(BTState.DEFEND_POSITION)
		BTState.STRAFE_SHOOT:
			if distance_to_target <= melee_range:
				_transition_to(BTState.MELEE_ATTACK)
			elif not player_behind_me and can_see_target:
				_transition_to(BTState.DEFEND_POSITION)
			elif not can_see_target and time_since_seen > 5.0:
				_transition_to(BTState.DEFEND_POSITION)

func _transition_to(new_state: BTState):
	if state_change_cooldown > 0:
		return
	state_change_cooldown = 0.5
	bt_state = new_state
	state_timer = 0.0

	match new_state:
		BTState.COVER_FIRE:
			cover_timer = 0.0
		BTState.STRAFE_SHOOT:
			strafe_direction = 1.0 if randf() < 0.5 else -1.0
			strafe_timer = 0.0

# =========================================================
# AGIR
# =========================================================

func _act(delta):
	match bt_state:
		BTState.PATROL:
			_act_patrol(delta)
		BTState.INVESTIGATE:
			_act_investigate(delta)
		BTState.DEFEND_POSITION:
			_act_defend(delta)
		BTState.COVER_FIRE:
			_act_cover_fire(delta)
		BTState.MELEE_ATTACK:
			_act_melee(delta)
		BTState.STRAFE_SHOOT:
			_act_strafe_shoot(delta)

func _act_patrol(delta):
	if patrol_points.is_empty():
		_smooth_stop(delta)
		_play_anim("idle", anim_idle)
		return
	var target = patrol_points[current_patrol_index]
	target.y = global_position.y
	if _arrived_at(target, 2.0):
		_smooth_stop(delta)
		_play_anim("idle", anim_idle)
		patrol_wait_timer += delta
		if patrol_wait_timer >= patrol_wait_time:
			patrol_wait_timer = 0.0
			current_patrol_index = (current_patrol_index + 1) % patrol_points.size()
	else:
		_move_toward(target, speed, delta)
		_face_direction_of_movement()
		_play_anim("walk", anim_walk)

func _act_investigate(delta):
	if last_known_position == Vector3.ZERO:
		_smooth_stop(delta)
		_play_anim("idle", anim_idle)
		return
	_move_toward(last_known_position, run_speed, delta)
	_face_direction_of_movement()
	_play_anim("run", anim_run)

func _act_defend(delta):
	_face_player()
	# Rester à la position initiale, tirer si possible
	var dist_from_home = global_position.distance_to(initial_position)
	if dist_from_home > 3.0:
		_move_toward(initial_position, speed, delta)
		if can_see_target and can_shoot and not is_reloading:
			_try_shoot()
			_play_anim("shoot_walk", anim_shoot_walk)
		else:
			_play_anim("walk", anim_walk)
	else:
		_smooth_stop(delta)
		if can_see_target and can_shoot and not is_reloading:
			_try_shoot()
			# Alterner entre tir debout et tir cover
			if state_timer > 3.0 and state_timer < 3.0 + cover_duration:
				_play_anim("crouch", anim_crouch)
			else:
				_play_anim("shoot", anim_shoot)
			if state_timer > 3.0 + cover_duration + 3.0:
				state_timer = 0.0
		else:
			_play_anim("idle", anim_idle)

func _act_cover_fire(delta):
	_face_player()
	_smooth_stop(delta)
	cover_timer += delta
	_play_anim("crouch", anim_crouch)
	if can_see_target and can_shoot and not is_reloading:
		_try_shoot()

func _act_melee(delta):
	_face_player()
	if distance_to_target > melee_range:
		_move_toward(player.global_position, run_speed, delta)
		_play_anim("run", anim_run)
	else:
		_smooth_stop(delta)
		_play_anim("melee", anim_melee)
		if melee_cooldown <= 0:
			_do_melee_attack()
			melee_cooldown = melee_rate

func _act_strafe_shoot(delta):
	_face_player()
	# Strafing gauche/droite tout en tirant
	strafe_timer += delta
	if strafe_timer >= strafe_change_interval:
		strafe_timer = 0.0
		strafe_direction *= -1.0

	var to_player_dir = (player.global_position - global_position).normalized()
	to_player_dir.y = 0
	var strafe_dir = Vector3(-to_player_dir.z, 0, to_player_dir.x) * strafe_direction
	var target_pos = global_position + strafe_dir * 5.0
	_move_toward(target_pos, strafe_speed, delta)

	if can_see_target and can_shoot and not is_reloading:
		_try_shoot()
		_play_anim("shoot_walk", anim_shoot_walk)
	else:
		_play_anim("run", anim_run)

# =========================================================
# MELEE
# =========================================================

func _do_melee_attack():
	if not player or not is_instance_valid(player):
		return
	if distance_to_target <= melee_range and player.has_method("take_damage"):
		player.take_damage(melee_damage)
		if ai_director:
			ai_director.register_player_damage()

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

func get_gun_tip_position() -> Vector3:
	return global_position + global_transform.basis * gun_tip_offset

func _fire_bullet():
	if bullet_scene == null or not is_inside_tree() or not get_tree():
		return
	if not player or not is_instance_valid(player):
		return

	var spawn_pos = get_gun_tip_position()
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

	# Hitscan — SEULEMENT sur le joueur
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
			_create_impact(result.position, result.normal)

func _add_bullet(bullet, spawn_pos: Vector3, direction: Vector3):
	if is_inside_tree() and get_tree():
		get_tree().current_scene.add_child(bullet)
		bullet.global_position = spawn_pos
		bullet.look_at(spawn_pos + direction, Vector3.UP)

func _create_impact(pos, normal_vec):
	if impact_scene == null or not get_tree():
		return
	var safe_normal = normal_vec
	if safe_normal.is_equal_approx(Vector3.UP) or safe_normal.is_equal_approx(Vector3.DOWN) or safe_normal.length() < 0.001:
		safe_normal = Vector3(0.01, normal_vec.y if normal_vec.length() > 0 else 1.0, 0.01).normalized()
	var impact = impact_scene.instantiate()
	if impact:
		get_tree().current_scene.add_child(impact)
		impact.global_position = pos + normal_vec * 0.02
		if safe_normal != Vector3.ZERO:
			impact.look_at(pos + safe_normal, Vector3.UP)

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
	if not is_dead and health > 0:
		if bt_state == BTState.PATROL:
			_transition_to(BTState.DEFEND_POSITION)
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
# RESPAWN — renaît après 10s, cadavre visible 20s
# =========================================================

func _respawn():
	has_respawned = true
	is_dead = false
	bt_state = BTState.DEFEND_POSITION
	health = max_health
	ammo = max_ammo
	is_reloading = false
	current_anim = ""
	state_timer = 0.0
	state_change_cooldown = 0.0
	can_shoot = true
	fire_cooldown = 0.0
	has_ever_seen_player = false
	time_since_seen = 999.0
	player_behind_me = false

	# Respawn à la position initiale
	global_position = initial_position
	_snap_to_ground()
	_generate_patrol_points()

	if anim_player:
		anim_player.stop()
		_play_anim("idle", anim_idle)

# =========================================================
# BLOOD SPLATTER — optimisé, matériau pré-alloué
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
	# Réduit de 4 à 2 particules pour la performance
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

func _generate_patrol_points():
	patrol_points.clear()
	for i in range(4):
		var angle = (PI * 2.0 / 4.0) * i
		var offset = Vector3(cos(angle) * patrol_radius, 0, sin(angle) * patrol_radius)
		var point = initial_position + offset
		point.y = initial_position.y
		patrol_points.append(point)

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
	var no_loop_anims = [anim_die, anim_melee, anim_grenade, anim_reload]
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

# Compatibilité
func get_health():
	return health

func get_ammo():
	return ammo

func shoot_at_player():
	_try_shoot()

func shoot():
	_fire_bullet()

func reload():
	if is_dead:
		return
	is_reloading = true
	reload_timer = 2.5
	if anim_player and anim_reload != "":
		anim_player.play(anim_reload)

func look_at_player():
	_face_player()
