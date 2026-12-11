// res:// assets for Roblox instances: GLB visuals with skeletal clips,
// trimesh collision, audio, point lights and Godot navigation meshes.
// On Roblox these would be uploaded asset ids; here MeshId/SoundId may name
// files inside the Godot project.
#include "runtime.h"

#include <godot_cpp/classes/resource_loader.hpp>
#include <godot_cpp/classes/packed_scene.hpp>
#include <godot_cpp/classes/animation_player.hpp>
#include <godot_cpp/classes/animation.hpp>
#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/classes/concave_polygon_shape3d.hpp>
#include <godot_cpp/classes/omni_light3d.hpp>
#include <godot_cpp/classes/audio_stream_player.hpp>
#include <godot_cpp/classes/audio_stream.hpp>
#include <godot_cpp/classes/navigation_region3d.hpp>
#include <godot_cpp/classes/navigation_mesh.hpp>
#include <godot_cpp/classes/navigation_server3d.hpp>
#include <godot_cpp/classes/world3d.hpp>
#include <godot_cpp/classes/geometry_instance3d.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/classes/cpu_particles3d.hpp>
#include <godot_cpp/classes/quad_mesh.hpp>
#include <godot_cpp/classes/gradient.hpp>
#include <godot_cpp/classes/gradient_texture2d.hpp>
#include <godot_cpp/classes/curve.hpp>
#include <godot_cpp/classes/texture2d.hpp>
#include <godot_cpp/core/object.hpp>
#include <map>

#include "lua.h"
#include "lualib.h"

using namespace godot;

namespace rbx {

static RobloxRuntime *RT = nullptr;

struct Visual {
	Node3D *root = nullptr;
	AnimationPlayer *anim = nullptr;
	OmniLight3D *light = nullptr;
	std::vector<CollisionShape3D *> trimesh;
	String current;
};
static std::map<int, Visual> visuals;

static Body *checkbody(lua_State *L, int i) {
	Body *b = RT->body((int)luaL_checkinteger(L, i));
	if (!b) luaL_error(L, "invalid body");
	return b;
}

static AnimationPlayer *find_player(Node *n) {
	if (auto *a = Object::cast_to<AnimationPlayer>(n)) return a;
	for (int i = 0; i < n->get_child_count(); i++)
		if (auto *a = find_player(n->get_child(i))) return a;
	return nullptr;
}

static void merge_aabb(Node *n, const Transform3D &parent, AABB &box, bool &any) {
	Transform3D t = parent;
	if (auto *n3 = Object::cast_to<Node3D>(n)) t = parent * n3->get_transform();
	if (auto *g = Object::cast_to<GeometryInstance3D>(n)) {
		AABB a = t.xform(g->get_aabb());
		if (!any) box = a, any = true;
		else box = box.merge(a);
	}
	for (int i = 0; i < n->get_child_count(); i++) merge_aabb(n->get_child(i), t, box, any);
}

static void clear_visual(int id) {
	auto it = visuals.find(id);
	if (it == visuals.end()) return;
	if (it->second.root) it->second.root->queue_free();
	it->second.root = nullptr;
	it->second.anim = nullptr;
}

// body_set_visual(id, path, sx,sy,sz, rot_y_degrees, offset x,y,z) -> mesh size (Vector3), clips{}
static int l_body_set_visual(lua_State *L) {
	int id = (int)luaL_checkinteger(L, 1);
	Body *b = checkbody(L, 1);
	String path = String::utf8(luaL_checkstring(L, 2));
	clear_visual(id);
	Visual &v = visuals[id];
	b->custom_visual = false;
	if (path.is_empty()) {
		RT->rebuild_shape(id);
		return 0;
	}
	Ref<PackedScene> scene = ResourceLoader::get_singleton()->load(path);
	if (scene.is_null()) {
		UtilityFunctions::push_warning("MeshId could not be loaded: " + path);
		return 0;
	}
	Node *inst = scene->instantiate();
	auto *root = memnew(Node3D);
	root->add_child(inst);
	v.root = root;
	v.current = "";
	v.anim = find_player(inst);
	AABB box;
	bool any = false;
	merge_aabb(inst, Transform3D(), box, any);
	// Hide the stand-in box, keep the node so welds and offsets still apply.
	b->custom_visual = true;
	b->prim->set_visible(false);
	b->mesh->add_child(root);
	Vector3 size = any ? box.size : Vector3(1, 1, 1);
	lua_pushvector(L, size.x, size.y, size.z);
	lua_newtable(L);
	if (v.anim) {
		PackedStringArray clips = v.anim->get_animation_list();
		for (int i = 0; i < clips.size(); i++) {
			lua_pushstring(L, clips[i].utf8().get_data());
			lua_rawseti(L, -2, i + 1);
		}
	}
	Vector3 center = any ? box.get_center() : Vector3();
	lua_pushvector(L, center.x, center.y, center.z);
	return 3;
}

// body_visual_transform(id, scale x,y,z, cframe 12) places the model inside the part.
static int l_body_visual_transform(lua_State *L) {
	int id = (int)luaL_checkinteger(L, 1);
	auto it = visuals.find(id);
	if (it == visuals.end() || !it->second.root) return 0;
	double n[12];
	for (int k = 0; k < 12; k++) n[k] = luaL_checknumber(L, 5 + k);
	Basis basis(n[3], n[4], n[5], n[6], n[7], n[8], n[9], n[10], n[11]);
	basis.scale_local(Vector3(luaL_checknumber(L, 2), luaL_checknumber(L, 3), luaL_checknumber(L, 4)));
	it->second.root->set_transform(Transform3D(basis, Vector3(n[0], n[1], n[2])));
	return 0;
}

// body_play(id, clip, blend, speed, loop) -> length or nil
static int l_body_play(lua_State *L) {
	int id = (int)luaL_checkinteger(L, 1);
	auto it = visuals.find(id);
	if (it == visuals.end() || !it->second.anim) return 0;
	AnimationPlayer *a = it->second.anim;
	String clip = String::utf8(luaL_checkstring(L, 2));
	if (!a->has_animation(clip)) return 0;
	Ref<Animation> anim = a->get_animation(clip);
	if (lua_isboolean(L, 5)) anim->set_loop_mode(lua_toboolean(L, 5) ? Animation::LOOP_LINEAR : Animation::LOOP_NONE);
	double blend = luaL_optnumber(L, 3, 0.13);
	a->play(clip, blend, 1.0);
	a->set_speed_scale(luaL_optnumber(L, 4, 1.0));
	it->second.current = clip;
	lua_pushnumber(L, anim->get_length());
	return 1;
}

static int l_body_anim_speed(lua_State *L) {
	auto it = visuals.find((int)luaL_checkinteger(L, 1));
	if (it != visuals.end() && it->second.anim) it->second.anim->set_speed_scale(luaL_checknumber(L, 2));
	return 0;
}

static int l_body_anim_stop(lua_State *L) {
	auto it = visuals.find((int)luaL_checkinteger(L, 1));
	if (it != visuals.end() && it->second.anim) it->second.anim->stop();
	return 0;
}

// Visual tint/transparency of a res:// model (material overrides on every mesh).
static void tint_tree(Node *n, const Ref<Material> &mat, float transparency) {
	if (auto *g = Object::cast_to<GeometryInstance3D>(n)) {
		g->set_material_override(mat);
		g->set_transparency(transparency);
	}
	for (int i = 0; i < n->get_child_count(); i++) tint_tree(n->get_child(i), mat, transparency);
}

// body_visual_style(id, transparency, override r,g,b,a (a=0 none))
static int l_body_visual_style(lua_State *L) {
	auto it = visuals.find((int)luaL_checkinteger(L, 1));
	if (it == visuals.end() || !it->second.root) return 0;
	float t = (float)luaL_checknumber(L, 2);
	Ref<StandardMaterial3D> mat;
	if (lua_gettop(L) >= 6 && luaL_checknumber(L, 6) > 0) {
		mat.instantiate();
		mat->set_albedo(Color(luaL_checknumber(L, 3), luaL_checknumber(L, 4), luaL_checknumber(L, 5), luaL_checknumber(L, 6)));
		mat->set_shading_mode(BaseMaterial3D::SHADING_MODE_UNSHADED);
		if (luaL_checknumber(L, 6) < 1) mat->set_transparency(BaseMaterial3D::TRANSPARENCY_ALPHA);
	}
	tint_tree(it->second.root, mat, t);
	it->second.root->set_visible(t < 0.999f);
	return 0;
}

// Exact static collision from every mesh in a scene (for anchored map geometry).
static void collect_faces(Node *n, const Transform3D &parent, PackedVector3Array &faces) {
	Transform3D t = parent;
	if (auto *n3 = Object::cast_to<Node3D>(n)) t = parent * n3->get_transform();
	if (auto *m = Object::cast_to<MeshInstance3D>(n)) {
		Ref<Mesh> mesh = m->get_mesh();
		if (mesh.is_valid()) {
			PackedVector3Array f = mesh->get_faces();
			for (int i = 0; i < f.size(); i++) faces.push_back(t.xform(f[i]));
		}
	}
	for (int i = 0; i < n->get_child_count(); i++) collect_faces(n->get_child(i), t, faces);
}

static int l_body_set_trimesh(lua_State *L) {
	int id = (int)luaL_checkinteger(L, 1);
	Body *b = checkbody(L, 1);
	String path = String::utf8(luaL_checkstring(L, 2));
	Visual &v = visuals[id];
	for (auto *c : v.trimesh) c->queue_free();
	v.trimesh.clear();
	Ref<PackedScene> scene = ResourceLoader::get_singleton()->load(path);
	if (scene.is_null()) return 0;
	Node *inst = scene->instantiate();
	PackedVector3Array faces;
	collect_faces(inst, Transform3D(), faces);
	inst->queue_free();
	if (faces.is_empty()) return 0;
	Ref<ConcavePolygonShape3D> shape;
	shape.instantiate();
	shape->set_backface_collision_enabled(true);
	shape->set_faces(faces);
	auto *col = memnew(CollisionShape3D);
	col->set_shape(shape);
	col->set_meta("rbx_id", id);
	b->node->add_child(col);
	v.trimesh.push_back(col);
	// The stand-in box no longer collides.
	b->col->set_disabled(true);
	lua_pushinteger(L, faces.size() / 3);
	return 1;
}

// body_light(id, enabled, r,g,b, range, energy, shadows)
static int l_body_light(lua_State *L) {
	int id = (int)luaL_checkinteger(L, 1);
	Body *b = checkbody(L, 1);
	Visual &v = visuals[id];
	if (!v.light) {
		v.light = memnew(OmniLight3D);
		b->mesh->add_child(v.light);
	}
	// Toggling light visibility trips a Godot 4.7 renderer bug
	// ("did not unpair geometries from light"), so "off" is zero energy.
	bool on = lua_toboolean(L, 2);
	v.light->set_color(Color(luaL_checknumber(L, 3), luaL_checknumber(L, 4), luaL_checknumber(L, 5)));
	v.light->set_param(Light3D::PARAM_RANGE, on ? luaL_checknumber(L, 6) : 0.01);
	v.light->set_param(Light3D::PARAM_ENERGY, on ? luaL_checknumber(L, 7) : 0.0);
	bool shadow = on && lua_toboolean(L, 8);
	if (v.light->has_shadow() != shadow) v.light->set_shadow(shadow);
	return 0;
}

// ---------------------------------------------------------------- particles
// ParticleEmitter -> CPUParticles3D under the part's holder node (works on every renderer).
// Settings come as one Lua table built by assets.luau; colours/sizes are full sequences.

struct Emitter { int body = -1; ObjectID node; int amount = -1; };
static std::map<int, Emitter> emitters;

static double fnum(lua_State *L, int t, const char *k, double def) {
	lua_getfield(L, t, k);
	double v = lua_isnumber(L, -1) ? lua_tonumber(L, -1) : def;
	lua_pop(L, 1);
	return v;
}
static bool fbool(lua_State *L, int t, const char *k, bool def) {
	lua_getfield(L, t, k);
	bool v = lua_isnil(L, -1) ? def : lua_toboolean(L, -1);
	lua_pop(L, 1);
	return v;
}
static Vector3 fvec(lua_State *L, int t, const char *k, Vector3 def) {
	lua_getfield(L, t, k);
	Vector3 v = def;
	if (lua_istable(L, -1)) {
		int i = lua_gettop(L);
		v = Vector3(fnum(L, i, "x", def.x), fnum(L, i, "y", def.y), fnum(L, i, "z", def.z));
	}
	lua_pop(L, 1);
	return v;
}

static Ref<Texture2D> particle_texture(const String &path) {
	if (path.begins_with("res://") || path.begins_with("user://")) {
		Ref<Texture2D> t = ResourceLoader::get_singleton()->load(path);
		if (t.is_valid()) return t;
	}
	// default: soft round dot
	Ref<Gradient> g;
	g.instantiate();
	g->set_color(0, Color(1, 1, 1, 1));
	g->set_color(1, Color(1, 1, 1, 0));
	Ref<GradientTexture2D> d;
	d.instantiate();
	d->set_gradient(g);
	d->set_fill(GradientTexture2D::FILL_RADIAL);
	d->set_fill_from(Vector2(0.5, 0.5));
	d->set_fill_to(Vector2(0.5, 0.0));
	d->set_width(64);
	d->set_height(64);
	return d;
}

// Applies the settings table at index t. burst > 0: one-shot explosion of that many particles.
static void configure(lua_State *L, int t, CPUParticles3D *p, Emitter *e, int burst) {
	double life_min = fnum(L, t, "life_min", 1), life_max = MAX(life_min, fnum(L, t, "life_max", 1));
	double rate = fnum(L, t, "rate", 20);
	int amount = burst > 0 ? burst : (int)CLAMP(Math::ceil(rate * life_max) + 1, 1.0, 2000.0);
	if (!e || e->amount != amount) {
		p->set_amount(amount); // restarts emission, so only when it changes
		if (e) e->amount = amount;
	}
	p->set_lifetime(life_max);
	p->set_param_min(CPUParticles3D::PARAM_INITIAL_LINEAR_VELOCITY, fnum(L, t, "speed_min", 5));
	p->set_param_max(CPUParticles3D::PARAM_INITIAL_LINEAR_VELOCITY, fnum(L, t, "speed_max", 5));
	p->set_lifetime_randomness(life_max > 0 ? 1.0 - life_min / life_max : 0.0);
	p->set_direction(fvec(L, t, "dir", Vector3(0, 1, 0)));
	p->set_spread(CLAMP(fnum(L, t, "spread", 0), 0.0, 180.0));
	p->set_gravity(fvec(L, t, "accel", Vector3()));
	double drag = fnum(L, t, "drag", 0);
	p->set_param_min(CPUParticles3D::PARAM_DAMPING, drag * fnum(L, t, "speed_min", 5));
	p->set_param_max(CPUParticles3D::PARAM_DAMPING, drag * fnum(L, t, "speed_max", 5));
	p->set_param_min(CPUParticles3D::PARAM_ANGLE, fnum(L, t, "rot_min", 0));
	p->set_param_max(CPUParticles3D::PARAM_ANGLE, fnum(L, t, "rot_max", 0));
	p->set_param_min(CPUParticles3D::PARAM_ANGULAR_VELOCITY, fnum(L, t, "rotspeed_min", 0));
	p->set_param_max(CPUParticles3D::PARAM_ANGULAR_VELOCITY, fnum(L, t, "rotspeed_max", 0));
	p->set_speed_scale(MAX(0.0, fnum(L, t, "timescale", 1)));
	p->set_use_local_coordinates(fbool(L, t, "locked", false));
	p->set_emission_shape(CPUParticles3D::EMISSION_SHAPE_BOX);
	p->set_emission_box_extents(fvec(L, t, "box", Vector3(0.5, 0.5, 0.5)));

	// colour + alpha over lifetime
	PackedFloat32Array offs;
	PackedColorArray cols;
	lua_getfield(L, t, "colors");
	if (lua_istable(L, -1)) {
		int n = lua_objlen(L, -1);
		for (int i = 1; i <= n; i++) {
			lua_rawgeti(L, -1, i);
			int k = lua_gettop(L);
			offs.push_back(fnum(L, k, "t", 0));
			cols.push_back(Color(fnum(L, k, "r", 1), fnum(L, k, "g", 1), fnum(L, k, "b", 1), fnum(L, k, "a", 1)));
			lua_pop(L, 1);
		}
	}
	lua_pop(L, 1);
	if (offs.size() >= 1) {
		Ref<Gradient> g;
		g.instantiate();
		g->set_offsets(offs);
		g->set_colors(cols);
		p->set_color_ramp(g);
	}
	// size over lifetime (studs)
	double max_size = 0.001;
	Ref<Curve> c;
	c.instantiate();
	lua_getfield(L, t, "sizes");
	if (lua_istable(L, -1)) {
		int n = lua_objlen(L, -1);
		for (int i = 1; i <= n; i++) {
			lua_rawgeti(L, -1, i);
			max_size = MAX(max_size, fnum(L, lua_gettop(L), "s", 1));
			lua_pop(L, 1);
		}
		c->set_max_value(max_size);
		for (int i = 1; i <= n; i++) {
			lua_rawgeti(L, -1, i);
			int k = lua_gettop(L);
			c->add_point(Vector2(fnum(L, k, "t", 0), fnum(L, k, "s", 1)));
			lua_pop(L, 1);
		}
	}
	lua_pop(L, 1);
	if (c->get_point_count() > 0) {
		p->set_param_curve(CPUParticles3D::PARAM_SCALE, c);
		p->set_param_min(CPUParticles3D::PARAM_SCALE, 1.0);
		p->set_param_max(CPUParticles3D::PARAM_SCALE, 1.0);
	}

	// look: camera-facing quad, unshaded, vertex colour; LightEmission > 0 glows (additive)
	lua_getfield(L, t, "texture");
	String tex = lua_isstring(L, -1) ? String::utf8(lua_tostring(L, -1)) : String();
	lua_pop(L, 1);
	Ref<QuadMesh> q = p->get_mesh();
	if (q.is_null()) {
		q.instantiate();
		q->set_size(Vector2(1, 1));
		p->set_mesh(q);
	}
	Ref<StandardMaterial3D> m = q->get_material();
	if (m.is_null() || m->get_meta("tex", String()) != tex) {
		m.instantiate();
		m->set_shading_mode(BaseMaterial3D::SHADING_MODE_UNSHADED);
		m->set_flag(BaseMaterial3D::FLAG_ALBEDO_FROM_VERTEX_COLOR, true);
		m->set_transparency(BaseMaterial3D::TRANSPARENCY_ALPHA);
		m->set_billboard_mode(BaseMaterial3D::BILLBOARD_PARTICLES);
		m->set_texture(BaseMaterial3D::TEXTURE_ALBEDO, particle_texture(tex));
		m->set_meta("tex", tex);
		q->set_material(m);
	}
	double glow = fnum(L, t, "light_emission", 0), bright = fnum(L, t, "brightness", 1);
	m->set_blend_mode(glow > 0.5 ? BaseMaterial3D::BLEND_MODE_ADD : BaseMaterial3D::BLEND_MODE_MIX);
	m->set_albedo(Color(bright, bright, bright, 1));
	m->set_flag(BaseMaterial3D::FLAG_DISABLE_FOG, glow > 0.5);

	bool on = burst > 0 || (fbool(L, t, "enabled", true) && rate > 0);
	if (p->is_emitting() != on) p->set_emitting(on);
}

static CPUParticles3D *emitter_node(int eid) {
	auto it = emitters.find(eid);
	if (it == emitters.end()) return nullptr;
	return Object::cast_to<CPUParticles3D>(ObjectDB::get_instance(it->second.node));
}

// emitter_set(body, eid, settings): create or update a continuous emitter on a part.
static int l_emitter_set(lua_State *L) {
	int id = (int)luaL_checkinteger(L, 1);
	Body *b = checkbody(L, 1);
	int eid = (int)luaL_checkinteger(L, 2);
	luaL_checktype(L, 3, LUA_TTABLE);
	CPUParticles3D *p = emitter_node(eid);
	if (p && emitters[eid].body != id) {
		p->queue_free();
		p = nullptr;
	}
	if (!p) {
		p = memnew(CPUParticles3D);
		p->set_emitting(false);
		b->mesh->add_child(p);
		emitters[eid] = Emitter{ id, ObjectID(p->get_instance_id()), -1 };
	}
	configure(L, 3, p, &emitters[eid], 0);
	return 0;
}

// emitter_emit(body, settings, count): one-shot burst that frees itself.
static int l_emitter_emit(lua_State *L) {
	Body *b = checkbody(L, 1);
	luaL_checktype(L, 2, LUA_TTABLE);
	int n = (int)CLAMP(luaL_checkinteger(L, 3), 1, 2000);
	CPUParticles3D *p = memnew(CPUParticles3D);
	p->set_one_shot(true);
	p->set_explosiveness_ratio(1.0);
	b->mesh->add_child(p);
	configure(L, 2, p, nullptr, n);
	p->set_use_local_coordinates(false);
	p->connect("finished", Callable(p, "queue_free"));
	p->restart();
	return 0;
}

// emitter_remove(eid, clear_only): stop (and delete) an emitter.
static int l_emitter_remove(lua_State *L) {
	int eid = (int)luaL_checkinteger(L, 1);
	bool clear_only = lua_toboolean(L, 2);
	CPUParticles3D *p = emitter_node(eid);
	if (clear_only) {
		if (p) p->restart(); // drops live particles
		return 0;
	}
	if (p) p->queue_free();
	emitters.erase(eid);
	return 0;
}

void forget_visual(int id) {
	for (auto it = emitters.begin(); it != emitters.end();) {
		if (it->second.body == id) it = emitters.erase(it); // node dies with the body
		else ++it;
	}
	auto it = visuals.find(id);
	if (it == visuals.end()) return;
	for (auto *c : it->second.trimesh)
		if (c->is_inside_tree()) c->get_parent()->remove_child(c), c->queue_free();
	visuals.erase(it);
}

// ---------------------------------------------------------------- audio

static std::map<int, AudioStreamPlayer *> sounds;
static int next_sound = 1;

// audio_play(path, volume, looped, speed) -> id
static int l_audio_play(lua_State *L) {
	String path = String::utf8(luaL_checkstring(L, 1));
	Ref<AudioStream> stream = ResourceLoader::get_singleton()->load(path);
	if (stream.is_null()) return 0;
	auto *p = memnew(AudioStreamPlayer);
	p->set_stream(stream);
	double vol = luaL_optnumber(L, 2, 0.5);
	p->set_volume_db(vol <= 0.0001 ? -80.0 : 20.0 * log10(vol * 2.0));
	p->set_pitch_scale(MAX(0.01, luaL_optnumber(L, 4, 1.0)));
	if (lua_toboolean(L, 3)) {
		// Loop via the stream's own flag where supported.
		if (stream->has_method("set_loop")) stream->call("set_loop", true);
	}
	RT->add_child(p);
	p->play();
	int id = next_sound++;
	sounds[id] = p;
	lua_pushinteger(L, id);
	return 1;
}

static int l_audio_stop(lua_State *L) {
	auto it = sounds.find((int)luaL_checkinteger(L, 1));
	if (it == sounds.end()) return 0;
	it->second->stop();
	it->second->queue_free();
	sounds.erase(it);
	return 0;
}

static int l_audio_volume(lua_State *L) {
	auto it = sounds.find((int)luaL_checkinteger(L, 1));
	if (it == sounds.end()) return 0;
	double vol = luaL_checknumber(L, 2);
	it->second->set_volume_db(vol <= 0.0001 ? -80.0 : 20.0 * log10(vol * 2.0));
	return 0;
}

static int l_audio_playing(lua_State *L) {
	auto it = sounds.find((int)luaL_checkinteger(L, 1));
	lua_pushboolean(L, it != sounds.end() && it->second->is_playing());
	return 1;
}

// ---------------------------------------------------------------- navigation

static NavigationRegion3D *nav_region = nullptr;

static int l_nav_load(lua_State *L) {
	String path = String::utf8(luaL_checkstring(L, 1));
	Ref<NavigationMesh> mesh = ResourceLoader::get_singleton()->load(path);
	if (mesh.is_null()) return 0;
	if (!nav_region) {
		nav_region = memnew(NavigationRegion3D);
		RT->get_world()->add_child(nav_region);
	}
	nav_region->set_navigation_mesh(mesh);
	lua_pushboolean(L, 1);
	return 1;
}

static int l_nav_path(lua_State *L) {
	if (!nav_region) return 0;
	const float *a = luaL_checkvector(L, 1);
	const float *b = luaL_checkvector(L, 2);
	RID map = RT->get_world()->get_world_3d()->get_navigation_map();
	if (NavigationServer3D::get_singleton()->map_get_iteration_id(map) == 0) return 0;
	PackedVector3Array pts = NavigationServer3D::get_singleton()->map_get_path(map, Vector3(a[0], a[1], a[2]), Vector3(b[0], b[1], b[2]), true);
	lua_createtable(L, pts.size(), 0);
	for (int i = 0; i < pts.size(); i++) {
		lua_pushvector(L, pts[i].x, pts[i].y, pts[i].z);
		lua_rawseti(L, -2, i + 1);
	}
	return 1;
}

static int l_nav_closest(lua_State *L) {
	if (!nav_region) return 0;
	const float *a = luaL_checkvector(L, 1);
	RID map = RT->get_world()->get_world_3d()->get_navigation_map();
	Vector3 p = NavigationServer3D::get_singleton()->map_get_closest_point(map, Vector3(a[0], a[1], a[2]));
	lua_pushvector(L, p.x, p.y, p.z);
	return 1;
}

void open_assets(lua_State *L, RobloxRuntime *rt) {
	RT = rt;
	visuals.clear();
	sounds.clear();
	nav_region = nullptr;
	static const luaL_Reg fns[] = {
		{ "body_set_visual", l_body_set_visual },
		{ "body_visual_transform", l_body_visual_transform },
		{ "body_visual_style", l_body_visual_style },
		{ "body_play", l_body_play },
		{ "body_anim_speed", l_body_anim_speed },
		{ "body_anim_stop", l_body_anim_stop },
		{ "body_set_trimesh", l_body_set_trimesh },
		{ "body_light", l_body_light },
		{ "emitter_set", l_emitter_set },
		{ "emitter_emit", l_emitter_emit },
		{ "emitter_remove", l_emitter_remove },
		{ "audio_play", l_audio_play },
		{ "audio_stop", l_audio_stop },
		{ "audio_volume", l_audio_volume },
		{ "audio_playing", l_audio_playing },
		{ "nav_load", l_nav_load },
		{ "nav_path", l_nav_path },
		{ "nav_closest", l_nav_closest },
		{ nullptr, nullptr }
	};
	lua_getglobal(L, "native");
	luaL_register(L, nullptr, fns);
	lua_pop(L, 1);
}

} // namespace rbx
