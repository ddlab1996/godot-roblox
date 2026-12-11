#include "runtime.h"
#include <algorithm>
#include <godot_cpp/classes/physics_server3d.hpp>

#include <godot_cpp/classes/box_mesh.hpp>
#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/classes/box_shape3d.hpp>
#include <godot_cpp/classes/sphere_mesh.hpp>
#include <godot_cpp/classes/sphere_shape3d.hpp>
#include <godot_cpp/classes/cylinder_mesh.hpp>
#include <godot_cpp/classes/cylinder_shape3d.hpp>
#include <godot_cpp/classes/convex_polygon_shape3d.hpp>
#include <godot_cpp/classes/array_mesh.hpp>
#include <godot_cpp/classes/surface_tool.hpp>
#include <godot_cpp/classes/physics_material.hpp>
#include <godot_cpp/classes/directional_light3d.hpp>
#include <godot_cpp/classes/world_environment.hpp>
#include <godot_cpp/classes/environment.hpp>
#include <godot_cpp/classes/sky.hpp>
#include <godot_cpp/classes/procedural_sky_material.hpp>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include "lua.h"
#include "lualib.h"
#include "luacode.h"

using namespace godot;

namespace rbx {

RobloxRuntime *RobloxRuntime::singleton = nullptr;

void RobloxRuntime::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_place_path", "path"), &RobloxRuntime::set_place_path);
	ClassDB::bind_method(D_METHOD("get_place_path"), &RobloxRuntime::get_place_path);
	ClassDB::bind_method(D_METHOD("set_autostart", "enabled"), &RobloxRuntime::set_autostart);
	ClassDB::bind_method(D_METHOD("get_autostart"), &RobloxRuntime::get_autostart);
	ClassDB::bind_method(D_METHOD("start"), &RobloxRuntime::start);
	ClassDB::bind_method(D_METHOD("stop"), &RobloxRuntime::stop);
	ClassDB::bind_method(D_METHOD("run_source", "source", "chunk"), &RobloxRuntime::run_source);
	ClassDB::bind_method(D_METHOD("on_touch", "body_rid", "other", "other_shape", "local_shape", "id", "began"), &RobloxRuntime::on_touch);
	ADD_PROPERTY(PropertyInfo(Variant::STRING, "place_path", PROPERTY_HINT_DIR), "set_place_path", "get_place_path");
	ClassDB::bind_method(D_METHOD("set_net_mode", "mode"), &RobloxRuntime::set_net_mode);
	ClassDB::bind_method(D_METHOD("get_net_mode"), &RobloxRuntime::get_net_mode);
	ClassDB::bind_method(D_METHOD("set_net_local_id", "id"), &RobloxRuntime::set_net_local_id);
	ClassDB::bind_method(D_METHOD("get_net_local_id"), &RobloxRuntime::get_net_local_id);
	ClassDB::bind_method(D_METHOD("set_net_name", "name"), &RobloxRuntime::set_net_name);
	ClassDB::bind_method(D_METHOD("get_net_name"), &RobloxRuntime::get_net_name);
	ClassDB::bind_method(D_METHOD("net_take_outbound"), &RobloxRuntime::net_take_outbound);
	ClassDB::bind_method(D_METHOD("net_deliver", "peer", "payload"), &RobloxRuntime::net_deliver);
	ADD_PROPERTY(PropertyInfo(Variant::STRING, "net_mode", PROPERTY_HINT_ENUM, "offline,host,client"), "set_net_mode", "get_net_mode");
	ADD_PROPERTY(PropertyInfo(Variant::INT, "net_local_id"), "set_net_local_id", "get_net_local_id");
	ADD_PROPERTY(PropertyInfo(Variant::STRING, "net_name"), "set_net_name", "get_net_name");
	ADD_PROPERTY(PropertyInfo(Variant::BOOL, "autostart"), "set_autostart", "get_autostart");
}

// ---------------------------------------------------------------- errors

void report_error(lua_State *L, const char *where) {
	const char *msg = lua_tostring(L, -1);
	UtilityFunctions::push_error(String("[Luau] ") + where + ": " + (msg ? msg : "(non-string error)"));
	lua_pop(L, 1);
}

static void interrupt(lua_State *L, int gc) {
	if (gc >= 0) return;
	RobloxRuntime *rt = RobloxRuntime::singleton;
	if (!rt || rt->step_started_usec == 0) return;
	// Roblox kills scripts that never yield; do the same instead of freezing Godot.
	if (Time::get_singleton()->get_ticks_usec() - rt->step_started_usec > 10000000ULL) {
		rt->step_started_usec = Time::get_singleton()->get_ticks_usec();
		luaL_error(L, "Script timeout: exhausted allowed execution time");
	}
}

// ---------------------------------------------------------------- lifecycle

void RobloxRuntime::_ready() {
	singleton = this;
	if (Engine::get_singleton()->is_editor_hint()) return;
	set_process(true);
	set_physics_process(true);
	set_process_input(true);
	world = memnew(Node3D);
	world->set_name("Workspace");
	add_child(world);
	camera = memnew(Camera3D);
	camera->set_fov(70);
	camera->set_far(5000);
	add_child(camera);
	camera->make_current();
	auto *sun = memnew(DirectionalLight3D);
	sun->set_name("Sun");
	sun->set_shadow(true);
	sun->set_rotation_degrees(Vector3(-55, 35, 0));
	add_child(sun);
	Ref<ProceduralSkyMaterial> skymat;
	skymat.instantiate();
	Ref<Sky> sky;
	sky.instantiate();
	sky->set_material(skymat);
	Ref<Environment> env;
	env.instantiate();
	env->set_background(Environment::BG_SKY);
	env->set_sky(sky);
	env->set_ambient_source(Environment::AMBIENT_SOURCE_SKY);
	env->set_tonemapper(Environment::TONE_MAPPER_FILMIC);
	auto *we = memnew(WorldEnvironment);
	we->set_name("Lighting");
	we->set_environment(env);
	add_child(we);
	if (autostart) start();
}

void RobloxRuntime::start() {
	if (started) return;
	started = true;
	L = luaL_newstate();
	luaL_openlibs(L);
	lua_callbacks(L)->interrupt = interrupt;
	open_bridge(L, this);
	open_gui(L, this);
	open_assets(L, this);
	String prelude = FileAccess::get_file_as_string("res://addons/roblox/runtime/prelude.luau");
	if (prelude.is_empty()) {
		UtilityFunctions::push_error("[Luau] addons/roblox/runtime/prelude.luau is missing");
		return;
	}
	if (!run_source(prelude, "@RobloxRuntime")) return;
	// Builtins become read-only; each script gets its own global table.
	luaL_sandbox(L);
	lua_getglobal(L, "__boot");
	CharString p = place_path.utf8();
	lua_pushstring(L, p.get_data());
	step_started_usec = Time::get_singleton()->get_ticks_usec();
	if (lua_pcall(L, 1, 0, 0) != 0) report_error(L, "boot");
	step_started_usec = 0;
}

void RobloxRuntime::stop() {
	if (!L) return;
	lua_close(L);
	L = nullptr;
	close_gui();
	for (size_t i = 0; i < bodies.size(); i++)
		if (bodies[i].alive) body_free((int)i);
	started = false;
}

void RobloxRuntime::_exit_tree() {
	stop();
	if (singleton == this) singleton = nullptr;
}

bool RobloxRuntime::run_source(const String &source, const String &chunk) {
	if (!L) return false;
	CharString src = source.utf8();
	CharString name = chunk.utf8();
	size_t size = 0;
	lua_CompileOptions opts = {};
	opts.optimizationLevel = 1;
	opts.debugLevel = 1;
	char *bytecode = luau_compile(src.get_data(), src.length(), &opts, &size);
	int status = luau_load(L, name.get_data(), bytecode, size, 0);
	::free(bytecode);
	if (status != 0) {
		report_error(L, name.get_data());
		return false;
	}
	if (lua_pcall(L, 0, 0, 0) != 0) {
		report_error(L, name.get_data());
		return false;
	}
	return true;
}

static void call_step(RobloxRuntime *rt, const char *fn, double dt) {
	lua_State *L = rt->state();
	if (!L) return;
	lua_getglobal(L, fn);
	if (!lua_isfunction(L, -1)) {
		lua_pop(L, 1);
		return;
	}
	lua_pushnumber(L, dt);
	rt->step_started_usec = Time::get_singleton()->get_ticks_usec();
	if (lua_pcall(L, 1, 0, 0) != 0) report_error(L, fn);
	rt->step_started_usec = 0;
}

void RobloxRuntime::_process(double dt) { call_step(this, "__render_step", dt); }

// Messages Luau queued with native.net_send: [[peer, payload, reliable], ...]
Array RobloxRuntime::net_take_outbound() {
	Array out;
	for (const NetOut &m : net_outbound) {
		Array item;
		item.push_back(m.peer);
		item.push_back(m.payload);
		item.push_back(m.reliable);
		out.push_back(item);
	}
	net_outbound.clear();
	return out;
}

// A message from the transport: hand it to the runtime's __net_in(peer, payload).
// Called from GDScript between frames, never from inside Luau.
void RobloxRuntime::net_deliver(int peer, const String &payload) {
	if (!L) return;
	lua_getglobal(L, "__net_in");
	if (!lua_isfunction(L, -1)) {
		lua_pop(L, 1);
		return;
	}
	lua_pushinteger(L, peer);
	CharString c = payload.utf8();
	lua_pushlstring(L, c.get_data(), c.length());
	step_started_usec = Time::get_singleton()->get_ticks_usec();
	if (lua_pcall(L, 2, 0, 0) != 0) report_error(L, "__net_in");
	step_started_usec = 0;
}
void RobloxRuntime::_physics_process(double dt) { call_step(this, "__physics_step", dt); }
void RobloxRuntime::_input(const Ref<InputEvent> &event) {
	if (L) pending_input.push_back(event);
}

// ---------------------------------------------------------------- bodies

Body *RobloxRuntime::body(int id) {
	if (id < 0 || id >= (int)bodies.size() || !bodies[id].alive) return nullptr;
	return &bodies[id];
}

int RobloxRuntime::body_new(int shape, Vector3 size) {
	int id;
	if (!free_ids.empty()) {
		id = free_ids.back();
		free_ids.pop_back();
	} else {
		id = (int)bodies.size();
		bodies.emplace_back();
	}
	Body &b = bodies[id];
	b = Body();
	b.alive = true;
	b.shape = shape;
	b.size = size;
	b.node = memnew(RigidBody3D);
	b.node->set_meta("rbx_id", id);
	b.node->set_use_continuous_collision_detection(true);
	Ref<PhysicsMaterial> pm;
	pm.instantiate();
	pm->set_friction(0.5);
	b.node->set_physics_material_override(pm);
	b.col = memnew(CollisionShape3D);
	b.col->set_meta("rbx_id", id);
	b.mesh = memnew(MeshInstance3D);
	b.material.instantiate();
	b.material->set_albedo(Color(0.64, 0.64, 0.64));
	b.material->set_roughness(0.8);
	b.prim = memnew(MeshInstance3D);
	b.mesh->add_child(b.prim);
	b.node->add_child(b.col);
	b.node->add_child(b.mesh);
	rebuild_shape(id);
	apply_collision(id);
	refresh_mass(id);
	return id;
}

void RobloxRuntime::body_free(int id) {
	Body *b = body(id);
	if (!b) return;
	for (int m : std::vector<int>(b->members)) detach(m);
	if (b->attached_to >= 0) detach(id);
	if (b->node) {
		if (b->node->is_inside_tree()) b->node->get_parent()->remove_child(b->node);
		b->node->queue_free();
	}
	forget_visual(id);
	*b = Body();
	free_ids.push_back(id);
}

static Ref<ArrayMesh> wedge_mesh(Vector3 s, PackedVector3Array &points) {
	Vector3 h = s * 0.5;
	// Roblox wedge: full height at the back (+Z), slope down to the front (-Z).
	Vector3 p[6] = {
		Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z),
		Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z)
	};
	points.clear();
	for (auto &v : p) points.push_back(v);
	int tris[] = { 0, 2, 1, 0, 3, 2, 3, 4, 5, 3, 5, 2, 0, 1, 5, 0, 5, 4, 0, 4, 3, 1, 2, 5 };
	Ref<SurfaceTool> st;
	st.instantiate();
	st->begin(Mesh::PRIMITIVE_TRIANGLES);
	for (int i = 0; i < 24; i++) st->add_vertex(p[tris[i]]);
	st->generate_normals();
	return st->commit();
}

// One mesh per primitive, scaled per part. Allocating a new mesh on every
// Size change was slow and trips a Godot 4.7 renderer bug with lights.
static Ref<Mesh> unit_mesh(int shape) {
	static Ref<BoxMesh> box;
	static Ref<SphereMesh> sphere;
	static Ref<CylinderMesh> cylinder;
	if (shape == 1) {
		if (sphere.is_null()) {
			sphere.instantiate();
			sphere->set_radius(0.5);
			sphere->set_height(1.0);
		}
		return sphere;
	}
	if (shape == 2) {
		if (cylinder.is_null()) {
			cylinder.instantiate();
			cylinder->set_top_radius(0.5);
			cylinder->set_bottom_radius(0.5);
			cylinder->set_height(1.0);
		}
		return cylinder;
	}
	if (box.is_null()) {
		box.instantiate();
		box->set_size(Vector3(1, 1, 1));
	}
	return box;
}

void RobloxRuntime::rebuild_shape(int id) {
	Body *b = body(id);
	if (!b) return;
	Vector3 s = b->size;
	Ref<Shape3D> current = b->col->get_shape();
	Basis prim_basis;
	b->col->set_rotation(Vector3());
	switch (b->shape) {
		case 1: {
			float r = MIN(s.x, MIN(s.y, s.z)) * 0.5f;
			Ref<SphereShape3D> sh = current;
			if (sh.is_null()) sh.instantiate();
			sh->set_radius(r);
			if (sh != current) b->col->set_shape(sh);
			b->prim->set_mesh(unit_mesh(1));
			prim_basis = Basis().scaled(Vector3(r * 2, r * 2, r * 2));
		} break;
		case 2: {
			// Roblox cylinders run along the part's X axis.
			float r = MIN(s.y, s.z) * 0.5f;
			Ref<CylinderShape3D> sh = current;
			if (sh.is_null()) sh.instantiate();
			sh->set_radius(r);
			sh->set_height(s.x);
			if (sh != current) b->col->set_shape(sh);
			b->col->set_rotation(Vector3(0, 0, Math_PI / 2));
			b->prim->set_mesh(unit_mesh(2));
			prim_basis = Basis::from_euler(Vector3(0, 0, Math_PI / 2)) * Basis().scaled(Vector3(r * 2, s.x, r * 2));
		} break;
		case 3: {
			PackedVector3Array pts;
			Ref<ArrayMesh> m = wedge_mesh(s, pts);
			Ref<ConvexPolygonShape3D> sh;
			sh.instantiate();
			sh->set_points(pts);
			b->col->set_shape(sh);
			b->prim->set_mesh(m);
		} break;
		default: {
			Ref<BoxShape3D> sh = current;
			if (sh.is_null()) sh.instantiate();
			sh->set_size(s);
			if (sh != current) b->col->set_shape(sh);
			b->prim->set_mesh(unit_mesh(0));
			prim_basis = Basis().scaled(s);
		}
	}
	b->prim->set_transform(Transform3D(prim_basis, Vector3()));
	b->prim->set_material_override(b->material);
	b->prim->set_visible(!b->custom_visual);
	if (b->touch && b->touch->get_child_count() > 0) {
		auto *tc = Object::cast_to<CollisionShape3D>(b->touch->get_child(0));
		tc->set_shape(b->col->get_shape());
		tc->set_rotation(b->col->get_rotation());
	}
	int root = b->attached_to >= 0 ? b->attached_to : id;
	refresh_mass(root);
}

void RobloxRuntime::apply_collision(int id) {
	Body *b = body(id);
	if (!b) return;
	// Collision groups pick the layer/mask; CanCollide=false parts sit on
	// bit 30, seen only by queries and touch areas.
	if (b->attached_to >= 0) {
		b->col->set_disabled(!b->can_collide);
		return;
	}
	b->col->set_disabled(false);
	b->node->set_collision_layer(b->can_collide ? b->layer : (1u << 30));
	b->node->set_collision_mask(b->can_collide ? b->mask : 0);
	b->node->set_freeze_mode(RigidBody3D::FREEZE_MODE_KINEMATIC);
	b->node->set_freeze_enabled(b->anchored);
	// Humanoid roots stay upright but may still turn about Y via angular velocity.
	b->node->set_axis_lock(PhysicsServer3D::BODY_AXIS_ANGULAR_X, b->lock_rotation);
	b->node->set_axis_lock(PhysicsServer3D::BODY_AXIS_ANGULAR_Z, b->lock_rotation);
}

static float volume_of(const Body &b) {
	Vector3 s = b.size;
	switch (b.shape) {
		case 1: {
			float r = MIN(s.x, MIN(s.y, s.z)) * 0.5f;
			return 4.18879f * r * r * r;
		}
		case 2: {
			float r = MIN(s.y, s.z) * 0.5f;
			return 3.14159f * r * r * s.x;
		}
		case 3: return s.x * s.y * s.z * 0.5f;
		default: return s.x * s.y * s.z;
	}
}

void RobloxRuntime::refresh_mass(int root) {
	Body *b = body(root);
	if (!b) return;
	// Plastic density is 0.7 mass units per cubic stud in Roblox.
	float mass = volume_of(*b) * 0.7f;
	for (int m : b->members)
		if (Body *mb = body(m)) mass += volume_of(*mb) * 0.7f;
	b->node->set_mass(MAX(mass, 0.01f));
}

Transform3D RobloxRuntime::body_xform(int id) {
	Body *b = body(id);
	if (!b) return Transform3D();
	if (b->attached_to >= 0) return body_xform(b->attached_to) * b->offset;
	if (!b->node->is_inside_tree()) return b->detached_xform;
	return b->node->get_global_transform();
}

void RobloxRuntime::body_set_xform(int id, const Transform3D &t) {
	Body *b = body(id);
	if (!b) return;
	if (b->attached_to >= 0) {
		// Moving a welded part moves the whole assembly, like Roblox.
		body_set_xform(b->attached_to, t * b->offset.affine_inverse());
		return;
	}
	b->detached_xform = t;
	if (b->node->is_inside_tree()) {
		b->node->set_global_transform(t);
		// Teleports must not be undone by the next physics integration.
		PhysicsServer3D::get_singleton()->body_set_state(b->node->get_rid(), PhysicsServer3D::BODY_STATE_TRANSFORM, t);
	}
}

void RobloxRuntime::set_in_world(int id, bool v) {
	Body *b = body(id);
	if (!b || b->in_world == v) return;
	b->in_world = v;
	if (b->attached_to >= 0) {
		b->mesh->set_visible(v);
		return;
	}
	if (v) {
		world->add_child(b->node);
		b->node->set_global_transform(b->detached_xform);
	} else {
		b->detached_xform = b->node->get_global_transform();
		world->remove_child(b->node);
	}
}

void RobloxRuntime::attach(int child, int root, const Transform3D &offset) {
	Body *c = body(child), *r = body(root);
	if (!c || !r || child == root) return;
	if (c->attached_to >= 0) detach(child);
	bool was_world = c->in_world;
	if (c->node->is_inside_tree()) {
		c->detached_xform = c->node->get_global_transform();
		world->remove_child(c->node);
	}
	c->in_world = was_world;
	c->attached_to = root;
	c->offset = offset;
	c->node->remove_child(c->col);
	c->node->remove_child(c->mesh);
	r->node->add_child(c->col);
	r->node->add_child(c->mesh);
	Transform3D local_col = Transform3D(Basis::from_euler(c->col->get_rotation()), Vector3());
	c->col->set_transform(offset * local_col);
	c->mesh->set_transform(offset);
	c->mesh->set_visible(was_world);
	if (c->touch) {
		c->node->remove_child(c->touch);
		r->node->add_child(c->touch);
		c->touch->set_transform(offset);
	}
	r->members.push_back(child);
	apply_collision(child);
	refresh_mass(root);
}

void RobloxRuntime::detach(int child) {
	Body *c = body(child);
	if (!c || c->attached_to < 0) return;
	int root = c->attached_to;
	Body *r = body(root);
	Transform3D world_t = body_xform(child);
	if (r) {
		r->node->remove_child(c->col);
		r->node->remove_child(c->mesh);
		if (c->touch) r->node->remove_child(c->touch);
		auto &m = r->members;
		m.erase(std::remove(m.begin(), m.end(), child), m.end());
	}
	Vector3 rot = c->shape == 2 ? Vector3(0, 0, Math_PI / 2) : Vector3();
	c->col->set_transform(Transform3D(Basis::from_euler(rot), Vector3()));
	c->mesh->set_transform(Transform3D());
	c->mesh->set_visible(true);
	c->node->add_child(c->col);
	c->node->add_child(c->mesh);
	if (c->touch) {
		c->node->add_child(c->touch);
		c->touch->set_transform(Transform3D());
	}
	c->attached_to = -1;
	c->detached_xform = world_t;
	bool inw = c->in_world;
	c->in_world = false;
	apply_collision(child);
	if (inw) set_in_world(child, true);
	if (r) {
		c->node->set_linear_velocity(r->node->get_linear_velocity());
		refresh_mass(root);
	}
}

void RobloxRuntime::watch_touch(int id, bool v) {
	Body *b = body(id);
	if (!b || (b->touch != nullptr) == v) return;
	if (!v) {
		b->touch->get_parent()->remove_child(b->touch);
		b->touch->queue_free();
		b->touch = nullptr;
		return;
	}
	b->touch = memnew(Area3D);
	b->touch->set_collision_layer(0);
	b->touch->set_collision_mask(0xFFFFFFFF);
	b->touch->set_monitorable(false);
	auto *tc = memnew(CollisionShape3D);
	tc->set_shape(b->col->get_shape());
	tc->set_rotation(b->col->get_rotation());
	// A hair larger so resting contact counts as touching.
	tc->set_scale(Vector3(1.04, 1.04, 1.04));
	b->touch->add_child(tc);
	b->touch->connect("body_shape_entered", Callable(this, "on_touch").bind(id, true));
	b->touch->connect("body_shape_exited", Callable(this, "on_touch").bind(id, false));
	Node *parent = b->attached_to >= 0 ? (Node *)body(b->attached_to)->node : (Node *)b->node;
	parent->add_child(b->touch);
	if (b->attached_to >= 0) b->touch->set_transform(b->offset);
}

int RobloxRuntime::id_from_collider(Object *collider, int shape_index) {
	auto *co = Object::cast_to<CollisionObject3D>(collider);
	if (!co) return -1;
	if (shape_index >= 0) {
		uint32_t owner = co->shape_find_owner(shape_index);
		Object *owner_obj = co->shape_owner_get_owner(owner);
		if (owner_obj && owner_obj->has_meta("rbx_id")) return (int)owner_obj->get_meta("rbx_id");
	}
	if (co->has_meta("rbx_id")) return (int)co->get_meta("rbx_id");
	return -1;
}

void RobloxRuntime::on_touch(RID, Node3D *other, int other_shape, int, int id, bool began) {
	if (!other) return;
	int oid = id_from_collider(other, other_shape);
	if (oid < 0 || oid == id) return;
	touches.push_back(id);
	touches.push_back(oid);
	touches.push_back(began ? 1 : 0);
}

} // namespace rbx
