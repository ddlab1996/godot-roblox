#pragma once
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/rigid_body3d.hpp>
#include <godot_cpp/classes/collision_shape3d.hpp>
#include <godot_cpp/classes/mesh_instance3d.hpp>
#include <godot_cpp/classes/area3d.hpp>
#include <godot_cpp/classes/camera3d.hpp>
#include <godot_cpp/classes/input_event.hpp>
#include <godot_cpp/classes/standard_material3d.hpp>
#include <vector>
#include <string>

struct lua_State;

namespace rbx {

struct Body {
	bool alive = false;
	godot::RigidBody3D *node = nullptr;
	godot::CollisionShape3D *col = nullptr;
	godot::MeshInstance3D *mesh = nullptr; // holder: offsets, custom models, lights
	godot::MeshInstance3D *prim = nullptr; // shared unit mesh scaled to Size
	godot::Area3D *touch = nullptr;
	godot::Ref<godot::StandardMaterial3D> material;
	int shape = 0; // 0 block, 1 ball, 2 cylinder, 3 wedge
	godot::Vector3 size{4, 1, 2};
	bool anchored = false, can_collide = true, in_world = false, lock_rotation = false;
	float transparency = 0;
	uint32_t layer = 1, mask = 1; // collision group bits
	bool custom_visual = false;    // a res:// model replaces the box mesh
	int attached_to = -1;              // assembly root when welded
	godot::Transform3D offset;         // relative to the root
	godot::Transform3D detached_xform; // used while not in the tree
	std::vector<int> members;          // welded parts riding on this root
};

class RobloxRuntime : public godot::Node3D {
	GDCLASS(RobloxRuntime, godot::Node3D)

	godot::String place_path = "res://place";
	bool autostart = true;
	lua_State *L = nullptr;
	godot::Node3D *world = nullptr;
	godot::Camera3D *camera = nullptr;
	std::vector<godot::Ref<godot::InputEvent>> pending_input;
	bool started = false;
	// networking (transport lives in GDScript, see addons/roblox/net.gd)
	godot::String net_mode = "offline"; // offline | host | client
	int net_local_id = 1;
	godot::String net_name;

protected:
	static void _bind_methods();

public:
	std::vector<Body> bodies;
	std::vector<int> free_ids;
	std::vector<int> touches; // flat triples: id, other, began
	uint64_t step_started_usec = 0;

	static RobloxRuntime *singleton;

	void set_place_path(const godot::String &p) { place_path = p; }
	godot::String get_place_path() const { return place_path; }
	void set_autostart(bool v) { autostart = v; }
	bool get_autostart() const { return autostart; }

	void _ready() override;
	void _process(double dt) override;
	void _physics_process(double dt) override;
	void _input(const godot::Ref<godot::InputEvent> &event) override;
	void _exit_tree() override;

	void set_net_mode(const godot::String &m) { net_mode = m; }
	godot::String get_net_mode() const { return net_mode; }
	void set_net_local_id(int id) { net_local_id = id; }
	int get_net_local_id() const { return net_local_id; }
	void set_net_name(const godot::String &n) { net_name = n; }
	godot::String get_net_name() const { return net_name; }
	godot::Array net_take_outbound();
	void net_deliver(int peer, const godot::String &payload);
	struct NetOut { int peer; godot::String payload; bool reliable; };
	std::vector<NetOut> net_outbound;

	void start();
	void stop();
	bool run_source(const godot::String &source, const godot::String &chunk);

	// body helpers used by the Lua bridge
	int body_new(int shape, godot::Vector3 size);
	void body_free(int id);
	Body *body(int id);
	void rebuild_shape(int id);
	void apply_collision(int id);
	void refresh_mass(int root);
	godot::Transform3D body_xform(int id);
	void body_set_xform(int id, const godot::Transform3D &t);
	void attach(int child, int root, const godot::Transform3D &offset);
	void detach(int child);
	void set_in_world(int id, bool v);
	void watch_touch(int id, bool v);
	void on_touch(godot::RID body_rid, godot::Node3D *other, int other_shape, int local_shape, int id, bool began);
	int id_from_collider(godot::Object *collider, int shape_index);

	godot::Node3D *get_world() const { return world; }
	godot::Camera3D *get_camera() const { return camera; }
	lua_State *state() const { return L; }
	std::vector<godot::Ref<godot::InputEvent>> take_input() {
		auto v = std::move(pending_input);
		pending_input.clear();
		return v;
	}
};

void open_bridge(lua_State *L, RobloxRuntime *rt);
void open_gui(lua_State *L, RobloxRuntime *rt);
void register_gui_types();
void close_gui();
void open_assets(lua_State *L, RobloxRuntime *rt);
void forget_visual(int id);
void report_error(lua_State *L, const char *where);

} // namespace rbx
