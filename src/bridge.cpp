// The `native` table: the only door between Luau and Godot. Everything
// Roblox-shaped (Instances, datatypes, services, movers) lives in prelude.luau.
#include "runtime.h"

#include <godot_cpp/classes/physics_direct_space_state3d.hpp>
#include <godot_cpp/classes/physics_ray_query_parameters3d.hpp>
#include <godot_cpp/classes/physics_shape_query_parameters3d.hpp>
#include <godot_cpp/classes/physics_server3d.hpp>
#include <godot_cpp/classes/sphere_shape3d.hpp>
#include <godot_cpp/classes/box_shape3d.hpp>
#include <godot_cpp/classes/world3d.hpp>
#include <godot_cpp/classes/physics_material.hpp>
#include <godot_cpp/classes/scene_tree.hpp>
#include <godot_cpp/classes/viewport.hpp>
#include <godot_cpp/classes/input.hpp>
#include <godot_cpp/classes/input_event_key.hpp>
#include <godot_cpp/classes/input_event_mouse_button.hpp>
#include <godot_cpp/classes/input_event_mouse_motion.hpp>
#include <godot_cpp/classes/input_event_screen_touch.hpp>
#include <godot_cpp/classes/input_event_screen_drag.hpp>
#include <godot_cpp/classes/os.hpp>
#include <godot_cpp/classes/dir_access.hpp>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/json.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/classes/project_settings.hpp>
#include <godot_cpp/classes/display_server.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/classes/directional_light3d.hpp>
#include <godot_cpp/classes/world_environment.hpp>
#include <godot_cpp/classes/environment.hpp>

#include "lua.h"
#include "lualib.h"
#include "luacode.h"

using namespace godot;

namespace rbx {

static RobloxRuntime *RT = nullptr;

static int checkid(lua_State *L, int i) { return (int)luaL_checkinteger(L, i); }

static Vector3 checkvec(lua_State *L, int i) {
	const float *v = luaL_checkvector(L, i);
	return Vector3(v[0], v[1], v[2]);
}

static void pushvec(lua_State *L, Vector3 v) { lua_pushvector(L, v.x, v.y, v.z); }

// CFrames cross the bridge as 12 numbers: position then the row-major rotation.
static Transform3D checkcf(lua_State *L, int i) {
	double n[12];
	for (int k = 0; k < 12; k++) n[k] = luaL_checknumber(L, i + k);
	Basis b(n[3], n[4], n[5], n[6], n[7], n[8], n[9], n[10], n[11]);
	return Transform3D(b, Vector3(n[0], n[1], n[2]));
}

static int pushcf(lua_State *L, const Transform3D &t) {
	lua_pushnumber(L, t.origin.x);
	lua_pushnumber(L, t.origin.y);
	lua_pushnumber(L, t.origin.z);
	Basis b = t.basis.orthonormalized();
	for (int r = 0; r < 3; r++)
		for (int c = 0; c < 3; c++) lua_pushnumber(L, b[r][c]);
	return 12;
}

static Body *checkbody(lua_State *L, int i) {
	Body *b = RT->body(checkid(L, i));
	if (!b) luaL_error(L, "invalid body");
	return b;
}

// ---------------------------------------------------------------- bodies

static int l_body_new(lua_State *L) {
	lua_pushinteger(L, RT->body_new((int)luaL_optinteger(L, 1, 0), checkvec(L, 2)));
	return 1;
}
static int l_body_free(lua_State *L) {
	RT->body_free(checkid(L, 1));
	return 0;
}
static int l_body_set_shape(lua_State *L) {
	Body *b = checkbody(L, 1);
	b->shape = (int)luaL_checkinteger(L, 2);
	b->size = checkvec(L, 3);
	RT->rebuild_shape(checkid(L, 1));
	if (b->attached_to >= 0) {
		// Keep a member's shape and mesh at its offset after a resize.
		Transform3D local(Basis::from_euler(b->col->get_rotation()), Vector3());
		b->col->set_transform(b->offset * Transform3D(Basis::from_euler(b->shape == 2 ? Vector3(0, 0, Math_PI / 2) : Vector3()), Vector3()));
		b->mesh->set_transform(b->offset);
	}
	return 0;
}
static int l_body_get_cframe(lua_State *L) { return pushcf(L, RT->body_xform(checkid(L, 1))); }
static int l_body_set_cframe(lua_State *L) {
	RT->body_set_xform(checkid(L, 1), checkcf(L, 2));
	return 0;
}
static int l_body_set_color(lua_State *L) {
	Body *b = checkbody(L, 1);
	Color c = b->material->get_albedo();
	b->material->set_albedo(Color(luaL_checknumber(L, 2), luaL_checknumber(L, 3), luaL_checknumber(L, 4), c.a));
	if (b->material->get_feature(BaseMaterial3D::FEATURE_EMISSION)) b->material->set_emission(b->material->get_albedo());
	return 0;
}
static int l_body_set_transparency(lua_State *L) {
	Body *b = checkbody(L, 1);
	float t = (float)luaL_checknumber(L, 2);
	b->transparency = t;
	Color c = b->material->get_albedo();
	c.a = 1.0f - CLAMP(t, 0.0f, 1.0f);
	b->material->set_albedo(c);
	b->material->set_transparency(t > 0.001f ? BaseMaterial3D::TRANSPARENCY_ALPHA_DEPTH_PRE_PASS : BaseMaterial3D::TRANSPARENCY_DISABLED);
	// Only touch render flags on real changes; toggling them every frame trips
	// a Godot 4.7 renderer bug ("did not unpair geometries from light").
	// A fully transparent part draws nothing through its material alpha.
	auto cast = t > 0.5f ? GeometryInstance3D::SHADOW_CASTING_SETTING_OFF : GeometryInstance3D::SHADOW_CASTING_SETTING_ON;
	if (b->prim->get_cast_shadows_setting() != cast) b->prim->set_cast_shadows_setting(cast);
	return 0;
}
static int l_body_set_material(lua_State *L) {
	Body *b = checkbody(L, 1);
	String m = luaL_checkstring(L, 2);
	bool neon = m == "Neon";
	b->material->set_feature(BaseMaterial3D::FEATURE_EMISSION, neon);
	if (neon) {
		b->material->set_emission(b->material->get_albedo());
		b->material->set_emission_energy_multiplier(2.0);
	}
	b->material->set_shading_mode(neon ? BaseMaterial3D::SHADING_MODE_UNSHADED : BaseMaterial3D::SHADING_MODE_PER_PIXEL);
	b->material->set_metallic((m == "Metal" || m == "DiamondPlate" || m == "CorrodedMetal") ? 0.8 : 0.0);
	b->material->set_roughness(m == "Glass" || m == "Ice" || m == "SmoothPlastic" ? 0.15 : (m == "Plastic" ? 0.6 : 0.9));
	// Friction per material, roughly Roblox's table.
	float friction = m == "Ice" ? 0.02f : (m == "Rubber" || m == "Fabric" ? 0.9f : (m == "Metal" ? 0.4f : 0.5f));
	b->node->get_physics_material_override()->set_friction(friction);
	return 0;
}
static int l_body_set_physical(lua_State *L) {
	Body *b = checkbody(L, 1);
	b->node->get_physics_material_override()->set_friction(luaL_checknumber(L, 2));
	b->node->get_physics_material_override()->set_bounce(luaL_checknumber(L, 3));
	return 0;
}
static int l_body_set_anchored(lua_State *L) {
	Body *b = checkbody(L, 1);
	b->anchored = lua_toboolean(L, 2);
	RT->apply_collision(checkid(L, 1));
	if (!b->anchored) b->node->set_sleeping(false);
	return 0;
}
static int l_body_set_cancollide(lua_State *L) {
	Body *b = checkbody(L, 1);
	b->can_collide = lua_toboolean(L, 2);
	RT->apply_collision(checkid(L, 1));
	return 0;
}
static int l_body_set_layers(lua_State *L) {
	Body *b = checkbody(L, 1);
	b->layer = (uint32_t)luaL_checknumber(L, 2);
	b->mask = (uint32_t)luaL_checknumber(L, 3);
	RT->apply_collision(checkid(L, 1));
	return 0;
}
// Diagnostics: layer, mask, frozen, in tree, shape disabled, attached_to.
static int l_body_debug(lua_State *L) {
	Body *b = checkbody(L, 1);
	lua_pushnumber(L, b->node->get_collision_layer());
	lua_pushnumber(L, b->node->get_collision_mask());
	lua_pushboolean(L, b->node->is_freeze_enabled());
	lua_pushboolean(L, b->node->is_inside_tree());
	lua_pushboolean(L, b->col->is_disabled());
	lua_pushinteger(L, b->attached_to);
	lua_pushinteger(L, b->node->get_child_count());
	return 7;
}
static int l_body_lock_rotation(lua_State *L) {
	Body *b = checkbody(L, 1);
	b->lock_rotation = lua_toboolean(L, 2);
	RT->apply_collision(checkid(L, 1));
	return 0;
}
static int l_body_set_in_world(lua_State *L) {
	RT->set_in_world(checkid(L, 1), lua_toboolean(L, 2));
	return 0;
}
static RigidBody3D *root_node(lua_State *L, int i) {
	Body *b = checkbody(L, i);
	if (b->attached_to >= 0) b = RT->body(b->attached_to);
	return b->node;
}
static int l_body_get_vel(lua_State *L) {
	pushvec(L, root_node(L, 1)->get_linear_velocity());
	return 1;
}
static int l_body_set_vel(lua_State *L) {
	RigidBody3D *n = root_node(L, 1);
	n->set_linear_velocity(checkvec(L, 2));
	n->set_sleeping(false);
	return 0;
}
static int l_body_get_angvel(lua_State *L) {
	pushvec(L, root_node(L, 1)->get_angular_velocity());
	return 1;
}
static int l_body_set_angvel(lua_State *L) {
	RigidBody3D *n = root_node(L, 1);
	n->set_angular_velocity(checkvec(L, 2));
	n->set_sleeping(false);
	return 0;
}
static int l_body_impulse(lua_State *L) {
	RigidBody3D *n = root_node(L, 1);
	if (lua_gettop(L) >= 3) n->apply_impulse(checkvec(L, 2), checkvec(L, 3) - n->get_global_position());
	else n->apply_central_impulse(checkvec(L, 2));
	return 0;
}
static int l_body_angular_impulse(lua_State *L) {
	root_node(L, 1)->apply_torque_impulse(checkvec(L, 2));
	return 0;
}
static int l_body_mass(lua_State *L) {
	lua_pushnumber(L, root_node(L, 1)->get_mass());
	return 1;
}
static int l_body_root(lua_State *L) {
	Body *b = checkbody(L, 1);
	lua_pushinteger(L, b->attached_to >= 0 ? b->attached_to : checkid(L, 1));
	return 1;
}
static int l_body_attach(lua_State *L) {
	RT->attach(checkid(L, 1), checkid(L, 2), checkcf(L, 3));
	return 0;
}
// Moves a welded member within its assembly without re-parenting nodes.
static int l_body_set_offset(lua_State *L) {
	Body *b = checkbody(L, 1);
	if (b->attached_to < 0) return 0;
	b->offset = checkcf(L, 2);
	Transform3D shape_rot(Basis::from_euler(b->shape == 2 ? Vector3(0, 0, Math_PI / 2) : Vector3()), Vector3());
	b->col->set_transform(b->offset * shape_rot);
	b->mesh->set_transform(b->offset);
	if (b->touch) b->touch->set_transform(b->offset);
	return 0;
}
static int l_body_detach(lua_State *L) {
	RT->detach(checkid(L, 1));
	return 0;
}
static int l_body_watch_touch(lua_State *L) {
	RT->watch_touch(checkid(L, 1), lua_toboolean(L, 2));
	return 0;
}
static int l_poll_touches(lua_State *L) {
	auto &t = RT->touches;
	lua_createtable(L, (int)t.size(), 0);
	for (size_t i = 0; i < t.size(); i++) {
		lua_pushinteger(L, t[i]);
		lua_rawseti(L, -2, (int)i + 1);
	}
	t.clear();
	return 1;
}
static int l_body_touching(lua_State *L) {
	Body *b = checkbody(L, 1);
	lua_newtable(L);
	if (!b->touch) return 1;
	TypedArray<Node3D> list = b->touch->get_overlapping_bodies();
	int n = 1;
	for (int i = 0; i < list.size(); i++) {
		auto *co = Object::cast_to<CollisionObject3D>(list[i]);
		if (!co || !co->has_meta("rbx_id")) continue;
		lua_pushinteger(L, (int)co->get_meta("rbx_id"));
		lua_rawseti(L, -2, n++);
	}
	return 1;
}

// ---------------------------------------------------------------- queries

static PhysicsDirectSpaceState3D *space() {
	return RT->get_world()->get_world_3d()->get_direct_space_state();
}

static TypedArray<RID> rids_from_table(lua_State *L, int i) {
	TypedArray<RID> out;
	if (!lua_istable(L, i)) return out;
	int n = lua_objlen(L, i);
	for (int k = 1; k <= n; k++) {
		lua_rawgeti(L, i, k);
		Body *b = RT->body((int)lua_tointeger(L, -1));
		lua_pop(L, 1);
		if (!b) continue;
		if (b->attached_to >= 0) b = RT->body(b->attached_to);
		out.push_back(b->node->get_rid());
	}
	return out;
}

// raycast(origin, direction, include_mode, ids, ignore_noncollide) -> id, position, normal
static int l_raycast(lua_State *L) {
	Vector3 from = checkvec(L, 1), dir = checkvec(L, 2);
	bool include = lua_toboolean(L, 3);
	bool collide_only = lua_toboolean(L, 5);
	Ref<PhysicsRayQueryParameters3D> q = PhysicsRayQueryParameters3D::create(from, from + dir, collide_only ? ~(1u << 30) : 0xFFFFFFFF);
	TypedArray<RID> listed = rids_from_table(L, 4);
	if (!include) q->set_exclude(listed);
	TypedArray<RID> skipped;
	for (int attempt = 0; attempt < 64; attempt++) {
		Dictionary hit = space()->intersect_ray(q);
		if (hit.is_empty()) return 0;
		Object *collider = hit["collider"];
		int id = RT->id_from_collider(collider, (int)hit["shape"]);
		RID rid = hit["rid"];
		if (include && !listed.has(rid)) {
			skipped.push_back(rid);
			q->set_exclude(skipped);
			continue;
		}
		if (id < 0) return 0;
		lua_pushinteger(L, id);
		pushvec(L, hit["position"]);
		pushvec(L, hit["normal"]);
		return 3;
	}
	return 0;
}

static int push_shape_hits(lua_State *L, Ref<PhysicsShapeQueryParameters3D> q) {
	TypedArray<Dictionary> hits = space()->intersect_shape(q, 512);
	lua_createtable(L, hits.size(), 0);
	for (int i = 0; i < hits.size(); i++) {
		Dictionary h = hits[i];
		lua_pushinteger(L, RT->id_from_collider(h["collider"], (int)h["shape"]));
		lua_rawseti(L, -2, i + 1);
	}
	return 1;
}
static int l_overlap_sphere(lua_State *L) {
	Ref<SphereShape3D> s;
	s.instantiate();
	s->set_radius(luaL_checknumber(L, 2));
	Ref<PhysicsShapeQueryParameters3D> q;
	q.instantiate();
	q->set_shape(s);
	q->set_transform(Transform3D(Basis(), checkvec(L, 1)));
	q->set_collision_mask(0xFFFFFFFF);
	return push_shape_hits(L, q);
}
static int l_overlap_box(lua_State *L) {
	Ref<BoxShape3D> s;
	s.instantiate();
	s->set_size(checkvec(L, 13));
	Ref<PhysicsShapeQueryParameters3D> q;
	q.instantiate();
	q->set_shape(s);
	q->set_transform(checkcf(L, 1));
	q->set_collision_mask(0xFFFFFFFF);
	return push_shape_hits(L, q);
}

// ---------------------------------------------------------------- world, camera, input

static int l_set_gravity(lua_State *L) {
	PhysicsServer3D::get_singleton()->area_set_param(RT->get_world()->get_world_3d()->get_space(),
			PhysicsServer3D::AREA_PARAM_GRAVITY, luaL_checknumber(L, 1));
	return 0;
}
static int l_camera_set(lua_State *L) {
	Camera3D *c = RT->get_camera();
	c->set_global_transform(checkcf(L, 1));
	if (lua_gettop(L) >= 13) c->set_fov(luaL_checknumber(L, 13));
	return 0;
}
static int l_viewport_size(lua_State *L) {
	Vector2 s = RT->get_viewport()->get_visible_rect().size;
	lua_pushnumber(L, s.x);
	lua_pushnumber(L, s.y);
	return 2;
}
static int l_mouse_pos(lua_State *L) {
	Vector2 p = RT->get_viewport()->get_mouse_position();
	lua_pushnumber(L, p.x);
	lua_pushnumber(L, p.y);
	return 2;
}
static int l_screen_ray(lua_State *L) {
	Vector2 p(luaL_checknumber(L, 1), luaL_checknumber(L, 2));
	pushvec(L, RT->get_camera()->project_ray_origin(p));
	pushvec(L, RT->get_camera()->project_ray_normal(p));
	return 2;
}
static int l_world_to_screen(lua_State *L) {
	Vector3 v = checkvec(L, 1);
	Camera3D *c = RT->get_camera();
	Vector2 p = c->unproject_position(v);
	lua_pushnumber(L, p.x);
	lua_pushnumber(L, p.y);
	lua_pushboolean(L, !c->is_position_behind(v));
	return 3;
}
static int l_mouse_mode(lua_State *L) {
	// 0 default, 1 lock center, 2 lock current (treated as captured)
	int m = (int)luaL_checkinteger(L, 1);
	Input::get_singleton()->set_mouse_mode(m == 0 ? Input::MOUSE_MODE_VISIBLE : Input::MOUSE_MODE_CAPTURED);
	return 0;
}
static int l_mouse_icon(lua_State *L) {
	Input::get_singleton()->set_mouse_mode(lua_toboolean(L, 1) ? Input::MOUSE_MODE_VISIBLE : Input::MOUSE_MODE_HIDDEN);
	return 0;
}

static void setfield_str(lua_State *L, const char *k, const char *v) {
	lua_pushstring(L, v);
	lua_setfield(L, -2, k);
}
static void setfield_num(lua_State *L, const char *k, double v) {
	lua_pushnumber(L, v);
	lua_setfield(L, -2, k);
}
static void setfield_bool(lua_State *L, const char *k, bool v) {
	lua_pushboolean(L, v);
	lua_setfield(L, -2, k);
}

static int l_poll_input(lua_State *L) {
	auto events = RT->take_input();
	lua_createtable(L, (int)events.size(), 0);
	int n = 1;
	for (auto &e : events) {
		lua_newtable(L);
		if (auto *k = Object::cast_to<InputEventKey>(e.ptr())) {
			if (k->is_echo()) {
				lua_pop(L, 1);
				continue;
			}
			setfield_str(L, "kind", "key");
			Key code = k->get_keycode() != KEY_NONE ? k->get_keycode() : k->get_physical_keycode();
			setfield_str(L, "key", OS::get_singleton()->get_keycode_string(code).utf8().get_data());
			setfield_bool(L, "pressed", k->is_pressed());
			// Left/right modifiers both report as one key in Godot.
			setfield_num(L, "location", (double)k->get_location());
		} else if (auto *b = Object::cast_to<InputEventMouseButton>(e.ptr())) {
			MouseButton btn = b->get_button_index();
			if (btn == MOUSE_BUTTON_WHEEL_UP || btn == MOUSE_BUTTON_WHEEL_DOWN) {
				if (!b->is_pressed()) {
					lua_pop(L, 1);
					continue;
				}
				setfield_str(L, "kind", "wheel");
				setfield_num(L, "delta", btn == MOUSE_BUTTON_WHEEL_UP ? 1 : -1);
			} else {
				setfield_str(L, "kind", "button");
				setfield_num(L, "button", (double)btn);
				setfield_bool(L, "pressed", b->is_pressed());
			}
			setfield_num(L, "x", b->get_position().x);
			setfield_num(L, "y", b->get_position().y);
		} else if (auto *m = Object::cast_to<InputEventMouseMotion>(e.ptr())) {
			setfield_str(L, "kind", "motion");
			setfield_num(L, "x", m->get_position().x);
			setfield_num(L, "y", m->get_position().y);
			setfield_num(L, "dx", m->get_relative().x);
			setfield_num(L, "dy", m->get_relative().y);
		} else if (auto *t = Object::cast_to<InputEventScreenTouch>(e.ptr())) {
			setfield_str(L, "kind", "touch");
			setfield_num(L, "index", t->get_index());
			setfield_bool(L, "pressed", t->is_pressed());
			setfield_num(L, "x", t->get_position().x);
			setfield_num(L, "y", t->get_position().y);
		} else if (auto *d = Object::cast_to<InputEventScreenDrag>(e.ptr())) {
			setfield_str(L, "kind", "drag");
			setfield_num(L, "index", d->get_index());
			setfield_num(L, "x", d->get_position().x);
			setfield_num(L, "y", d->get_position().y);
			setfield_num(L, "dx", d->get_relative().x);
			setfield_num(L, "dy", d->get_relative().y);
		} else {
			lua_pop(L, 1);
			continue;
		}
		lua_rawseti(L, -2, n++);
	}
	return 1;
}

// ---------------------------------------------------------------- misc

static int l_clock(lua_State *L) {
	lua_pushnumber(L, Time::get_singleton()->get_ticks_usec() / 1e6);
	return 1;
}
static int l_unix(lua_State *L) {
	lua_pushnumber(L, Time::get_singleton()->get_unix_time_from_system());
	return 1;
}
static int l_print(lua_State *L) {
	int level = (int)luaL_checkinteger(L, 1);
	String s = String::utf8(luaL_checkstring(L, 2));
	if (level == 0) UtilityFunctions::print(s);
	else if (level == 1) UtilityFunctions::push_warning(s), UtilityFunctions::print_rich("[color=yellow]" + s + "[/color]");
	else UtilityFunctions::push_error(s), UtilityFunctions::printerr(s);
	return 0;
}
static int l_net_mode(lua_State *L) {
	CharString m = RobloxRuntime::singleton ? RobloxRuntime::singleton->get_net_mode().utf8() : CharString();
	lua_pushstring(L, RobloxRuntime::singleton ? m.get_data() : "offline");
	return 1;
}
static int l_net_local_id(lua_State *L) {
	lua_pushinteger(L, RobloxRuntime::singleton ? RobloxRuntime::singleton->get_net_local_id() : 1);
	return 1;
}
static int l_net_name(lua_State *L) {
	CharString n = RobloxRuntime::singleton ? RobloxRuntime::singleton->get_net_name().utf8() : CharString();
	lua_pushstring(L, RobloxRuntime::singleton ? n.get_data() : "");
	return 1;
}
static int l_net_send(lua_State *L) {
	int peer = (int)luaL_checkinteger(L, 1);
	size_t len = 0;
	const char *data = luaL_checklstring(L, 2, &len);
	bool reliable = lua_isnoneornil(L, 3) ? true : lua_toboolean(L, 3);
	if (RobloxRuntime::singleton)
		RobloxRuntime::singleton->net_outbound.push_back({ peer, String::utf8(data, (int)len), reliable });
	return 0;
}
static int l_quit(lua_State *L) {
	RT->get_tree()->quit((int)luaL_optinteger(L, 1, 0));
	return 0;
}

static int l_fs_list(lua_State *L) {
	Ref<DirAccess> d = DirAccess::open(String::utf8(luaL_checkstring(L, 1)));
	lua_newtable(L);
	if (d.is_null()) return 1;
	int n = 1;
	PackedStringArray dirs = d->get_directories(), files = d->get_files();
	for (int i = 0; i < dirs.size(); i++) {
		lua_createtable(L, 0, 2);
		setfield_str(L, "name", dirs[i].utf8().get_data());
		setfield_bool(L, "dir", true);
		lua_rawseti(L, -2, n++);
	}
	for (int i = 0; i < files.size(); i++) {
		lua_createtable(L, 0, 2);
		setfield_str(L, "name", files[i].utf8().get_data());
		setfield_bool(L, "dir", false);
		lua_rawseti(L, -2, n++);
	}
	return 1;
}
static int l_fs_read(lua_State *L) {
	String path = String::utf8(luaL_checkstring(L, 1));
	if (!FileAccess::file_exists(path)) return 0;
	CharString s = FileAccess::get_file_as_string(path).utf8();
	lua_pushlstring(L, s.get_data(), s.length());
	return 1;
}
static int l_fs_exists(lua_State *L) {
	String path = String::utf8(luaL_checkstring(L, 1));
	lua_pushboolean(L, FileAccess::file_exists(path) || DirAccess::dir_exists_absolute(path));
	return 1;
}

// load(source, chunkname, env) -> function | nil, err
static int l_load(lua_State *L) {
	size_t len = 0;
	const char *src = luaL_checklstring(L, 1, &len);
	const char *name = luaL_checkstring(L, 2);
	luaL_checktype(L, 3, LUA_TTABLE);
	lua_CompileOptions opts = {};
	opts.optimizationLevel = 1;
	opts.debugLevel = 1;
	size_t size = 0;
	char *bytecode = luau_compile(src, len, &opts, &size);
	int status = luau_load(L, name, bytecode, size, 3);
	::free(bytecode);
	if (status != 0) {
		lua_pushnil(L);
		lua_insert(L, -2);
		return 2;
	}
	return 1;
}

static void push_variant(lua_State *L, const Variant &v, int depth = 0) {
	if (depth > 64) {
		lua_pushnil(L);
		return;
	}
	switch (v.get_type()) {
		case Variant::BOOL: lua_pushboolean(L, (bool)v); break;
		case Variant::INT: lua_pushnumber(L, (double)(int64_t)v); break;
		case Variant::FLOAT: lua_pushnumber(L, (double)v); break;
		case Variant::STRING: {
			CharString s = ((String)v).utf8();
			lua_pushlstring(L, s.get_data(), s.length());
		} break;
		case Variant::ARRAY: {
			Array a = v;
			lua_createtable(L, a.size(), 0);
			for (int i = 0; i < a.size(); i++) {
				push_variant(L, a[i], depth + 1);
				lua_rawseti(L, -2, i + 1);
			}
		} break;
		case Variant::DICTIONARY: {
			Dictionary d = v;
			Array keys = d.keys();
			lua_createtable(L, 0, keys.size());
			for (int i = 0; i < keys.size(); i++) {
				push_variant(L, keys[i], depth + 1);
				push_variant(L, d[keys[i]], depth + 1);
				lua_rawset(L, -3);
			}
		} break;
		default: lua_pushnil(L);
	}
}

static Variant to_variant(lua_State *L, int i, int depth = 0) {
	if (depth > 64) luaL_error(L, "nesting too deep");
	i = lua_absindex(L, i);
	switch (lua_type(L, i)) {
		case LUA_TBOOLEAN: return (bool)lua_toboolean(L, i);
		case LUA_TNUMBER: {
			double d = lua_tonumber(L, i);
			if (d == (double)(int64_t)d && fabs(d) < 9e15) return (int64_t)d;
			return d;
		}
		case LUA_TSTRING: return String::utf8(lua_tostring(L, i));
		case LUA_TTABLE: {
			int n = lua_objlen(L, i);
			if (n > 0) {
				Array a;
				for (int k = 1; k <= n; k++) {
					lua_rawgeti(L, i, k);
					a.push_back(to_variant(L, -1, depth + 1));
					lua_pop(L, 1);
				}
				return a;
			}
			Dictionary d;
			lua_pushnil(L);
			while (lua_next(L, i)) {
				if (lua_type(L, -2) == LUA_TSTRING) d[String::utf8(lua_tostring(L, -2))] = to_variant(L, -1, depth + 1);
				lua_pop(L, 1);
			}
			return d;
		}
		default: return Variant();
	}
}

static int l_json_decode(lua_State *L) {
	Ref<JSON> j;
	j.instantiate();
	if (j->parse(String::utf8(luaL_checkstring(L, 1))) != OK) luaL_error(L, "Can't parse JSON");
	push_variant(L, j->get_data());
	return 1;
}
static int l_json_encode(lua_State *L) {
	CharString s = JSON::stringify(to_variant(L, 1)).utf8();
	lua_pushlstring(L, s.get_data(), s.length());
	return 1;
}

// Vector3 is Luau's native vector; give the vector type Roblox members.
static int l_set_vector_metatable(lua_State *L) {
	luaL_checktype(L, 1, LUA_TTABLE);
	lua_pushvector(L, 0, 0, 0);
	lua_pushvalue(L, 1);
	lua_setmetatable(L, -2);
	lua_pop(L, 1);
	return 0;
}
static int l_fs_write(lua_State *L) {
	String path = String::utf8(luaL_checkstring(L, 1));
	if (!path.begins_with("user://")) luaL_error(L, "writes are limited to user://");
	size_t len = 0;
	const char *data = luaL_checklstring(L, 2, &len);
	Ref<FileAccess> f = FileAccess::open(path, FileAccess::WRITE);
	if (f.is_null()) return 0;
	f->store_string(String::utf8(data, (int)len));
	lua_pushboolean(L, 1);
	return 1;
}
// lighting(clock_time, brightness, fog_start, fog_end, fog r,g,b, ambient r,g,b)
static int l_lighting(lua_State *L) {
	Node *sun_node = RT->get_node_or_null(NodePath("Sun"));
	Node *env_node = RT->get_node_or_null(NodePath("Lighting"));
	double clock = luaL_checknumber(L, 1), brightness = luaL_checknumber(L, 2);
	if (auto *sun = Object::cast_to<DirectionalLight3D>(sun_node)) {
		// Noon points straight down; the sun sets in the west (+X).
		double angle = (clock - 6.0) / 12.0 * Math_PI;
		sun->set_rotation(Vector3(-sin(angle) * Math_PI / 2 - 0.0001, Math_PI / 2 * (cos(angle) >= 0 ? 1 : -1) * 0.3, 0));
		double up = sin(angle);
		sun->set_param(Light3D::PARAM_ENERGY, up > 0 ? brightness * 0.5 * MIN(1.0, up * 3) : 0.0);
	}
	if (auto *we = Object::cast_to<WorldEnvironment>(env_node)) {
		Ref<Environment> env = we->get_environment();
		double fog_end = luaL_checknumber(L, 4);
		env->set_fog_enabled(fog_end < 10000);
		if (fog_end < 10000) {
			env->set_fog_mode(Environment::FOG_MODE_DEPTH);
			env->set_fog_depth_begin(luaL_checknumber(L, 3));
			env->set_fog_depth_end(fog_end);
			env->set_fog_light_color(Color(luaL_checknumber(L, 5), luaL_checknumber(L, 6), luaL_checknumber(L, 7)));
		}
		env->set_ambient_light_color(Color(luaL_checknumber(L, 8), luaL_checknumber(L, 9), luaL_checknumber(L, 10)));
		env->set_ambient_light_sky_contribution(0.6);
	}
	return 0;
}

static int l_touch_screen(lua_State *L) {
	lua_pushboolean(L, DisplayServer::get_singleton()->is_touchscreen_available());
	return 1;
}

void open_bridge(lua_State *L, RobloxRuntime *rt) {
	RT = rt;
	static const luaL_Reg fns[] = {
		{ "body_new", l_body_new },
		{ "body_free", l_body_free },
		{ "body_set_shape", l_body_set_shape },
		{ "body_get_cframe", l_body_get_cframe },
		{ "body_set_cframe", l_body_set_cframe },
		{ "body_set_color", l_body_set_color },
		{ "body_set_transparency", l_body_set_transparency },
		{ "body_set_material", l_body_set_material },
		{ "body_set_physical", l_body_set_physical },
		{ "body_set_anchored", l_body_set_anchored },
		{ "body_set_cancollide", l_body_set_cancollide },
		{ "body_lock_rotation", l_body_lock_rotation },
		{ "body_set_layers", l_body_set_layers },
		{ "body_debug", l_body_debug },
		{ "body_set_in_world", l_body_set_in_world },
		{ "body_get_vel", l_body_get_vel },
		{ "body_set_vel", l_body_set_vel },
		{ "body_get_angvel", l_body_get_angvel },
		{ "body_set_angvel", l_body_set_angvel },
		{ "body_impulse", l_body_impulse },
		{ "body_angular_impulse", l_body_angular_impulse },
		{ "body_mass", l_body_mass },
		{ "body_root", l_body_root },
		{ "body_attach", l_body_attach },
		{ "body_detach", l_body_detach },
		{ "body_set_offset", l_body_set_offset },
		{ "body_watch_touch", l_body_watch_touch },
		{ "body_touching", l_body_touching },
		{ "poll_touches", l_poll_touches },
		{ "raycast", l_raycast },
		{ "overlap_sphere", l_overlap_sphere },
		{ "overlap_box", l_overlap_box },
		{ "set_gravity", l_set_gravity },
		{ "camera_set", l_camera_set },
		{ "viewport_size", l_viewport_size },
		{ "mouse_pos", l_mouse_pos },
		{ "screen_ray", l_screen_ray },
		{ "world_to_screen", l_world_to_screen },
		{ "mouse_mode", l_mouse_mode },
		{ "mouse_icon", l_mouse_icon },
		{ "poll_input", l_poll_input },
		{ "touch_screen", l_touch_screen },
		{ "set_vector_metatable", l_set_vector_metatable },
		{ "fs_write", l_fs_write },
		{ "lighting", l_lighting },
		{ "clock", l_clock },
		{ "unix", l_unix },
		{ "print", l_print },
		{ "quit", l_quit },
		{ "net_mode", l_net_mode },
		{ "net_local_id", l_net_local_id },
		{ "net_name", l_net_name },
		{ "net_send", l_net_send },
		{ "fs_list", l_fs_list },
		{ "fs_read", l_fs_read },
		{ "fs_exists", l_fs_exists },
		{ "load", l_load },
		{ "json_decode", l_json_decode },
		{ "json_encode", l_json_encode },
		{ nullptr, nullptr }
	};
	lua_newtable(L);
	luaL_register(L, nullptr, fns);
	lua_setglobal(L, "native");
}

} // namespace rbx
