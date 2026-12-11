// Roblox GuiObjects rendered as Godot Controls. Luau computes the layout
// (UDim2, AnchorPoint, layouts) and pushes final rects and styles here.
#include "runtime.h"

#include <godot_cpp/classes/canvas_layer.hpp>
#include <godot_cpp/classes/panel.hpp>
#include <godot_cpp/classes/label.hpp>
#include <godot_cpp/classes/line_edit.hpp>
#include <godot_cpp/classes/text_edit.hpp>
#include <godot_cpp/classes/style_box_flat.hpp>
#include <godot_cpp/classes/style_box_empty.hpp>
#include <godot_cpp/classes/theme_db.hpp>
#include <godot_cpp/classes/font.hpp>
#include <godot_cpp/classes/font_file.hpp>
#include <godot_cpp/classes/texture_rect.hpp>
#include <godot_cpp/classes/texture2d.hpp>
#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/image_texture.hpp>
#include <godot_cpp/classes/resource_loader.hpp>
#include <godot_cpp/classes/packed_scene.hpp>
#include <godot_cpp/classes/sub_viewport.hpp>
#include <godot_cpp/classes/camera3d.hpp>
#include <godot_cpp/classes/directional_light3d.hpp>
#include <godot_cpp/classes/world_environment.hpp>
#include <godot_cpp/classes/environment.hpp>
#include <godot_cpp/classes/animation_player.hpp>
#include <godot_cpp/classes/viewport_texture.hpp>
#include <godot_cpp/classes/file_access.hpp>
#include <unordered_map>
#include <cstring>
#include <godot_cpp/classes/viewport.hpp>
#include <godot_cpp/classes/rendering_server.hpp>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/os.hpp>
#include <string>
#include <godot_cpp/variant/utility_functions.hpp>

#include "lua.h"
#include "lualib.h"

using namespace godot;

namespace rbx {

struct GuiNode {
	bool alive = false;
	Panel *panel = nullptr;
	Label *label = nullptr;
	LineEdit *edit = nullptr;
	Ref<StyleBoxFlat> style;
	TextureRect *image = nullptr;
	// Last values pushed, so unchanged frames skip Godot theme/style updates.
	double style_key[10] = { -1 };
	double rect_key[8] = { -1 };
	double text_key[14] = { -1 };
	String font_path;
	String image_path;
	double image_key[5] = { -1 };
};

static std::unordered_map<std::string, Ref<Font>> font_cache;
static std::unordered_map<std::string, Ref<Texture2D>> texture_cache;

static std::vector<GuiNode> nodes;
static std::vector<int> free_nodes;
static CanvasLayer *layer = nullptr;
static RobloxRuntime *RT = nullptr;
static std::vector<int> gui_events; // flat: id, kind (1 focus lost, 2 focus lost by enter, 3 focused)

class GuiEvents : public Object {
	GDCLASS(GuiEvents, Object)
protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("submitted", "text", "id"), &GuiEvents::submitted);
		ClassDB::bind_method(D_METHOD("focus_exited", "id"), &GuiEvents::focus_exited);
		ClassDB::bind_method(D_METHOD("focus_entered", "id"), &GuiEvents::focus_entered);
	}
public:
	void submitted(const String &, int id) {
		gui_events.push_back(id);
		gui_events.push_back(2);
		if (id >= 0 && id < (int)nodes.size() && nodes[id].edit) nodes[id].edit->release_focus();
	}
	void focus_exited(int id) {
		gui_events.push_back(id);
		gui_events.push_back(1);
	}
	void focus_entered(int id) {
		gui_events.push_back(id);
		gui_events.push_back(3);
	}
};
static GuiEvents *events_obj = nullptr;

void register_gui_types() { GDREGISTER_CLASS(GuiEvents); }

static CanvasLayer *ensure_layer() {
	if (!layer) {
		layer = memnew(CanvasLayer);
		layer->set_name("PlayerGui");
		layer->set_layer(10);
		RT->add_child(layer);
	}
	if (!events_obj) events_obj = memnew(GuiEvents);
	return layer;
}

static GuiNode *node(lua_State *L, int i) {
	int id = (int)luaL_checkinteger(L, i);
	if (id < 0 || id >= (int)nodes.size() || !nodes[id].alive) luaL_error(L, "invalid gui node");
	return &nodes[id];
}

static int l_gui_new(lua_State *L) {
	ensure_layer();
	int kind = (int)luaL_optinteger(L, 1, 0);
	int id;
	if (!free_nodes.empty()) {
		id = free_nodes.back();
		free_nodes.pop_back();
	} else {
		id = (int)nodes.size();
		nodes.emplace_back();
	}
	GuiNode &n = nodes[id];
	n = GuiNode();
	n.alive = true;
	n.panel = memnew(Panel);
	n.panel->set_mouse_filter(Control::MOUSE_FILTER_IGNORE);
	n.style.instantiate();
	n.style->set_bg_color(Color(1, 1, 1, 1));
	n.panel->add_theme_stylebox_override("panel", n.style);
	if (kind == 1) {
		n.edit = memnew(LineEdit);
		n.edit->set_anchors_and_offsets_preset(Control::PRESET_FULL_RECT);
		Ref<StyleBoxEmpty> empty;
		empty.instantiate();
		n.edit->add_theme_stylebox_override("normal", empty);
		n.edit->add_theme_stylebox_override("focus", empty);
		n.edit->add_theme_stylebox_override("read_only", empty);
		n.edit->connect("text_submitted", Callable(events_obj, "submitted").bind(id));
		n.edit->connect("focus_exited", Callable(events_obj, "focus_exited").bind(id));
		n.edit->connect("focus_entered", Callable(events_obj, "focus_entered").bind(id));
		n.panel->add_child(n.edit);
	} else {
		n.label = memnew(Label);
		n.label->set_anchors_and_offsets_preset(Control::PRESET_FULL_RECT);
		n.label->set_mouse_filter(Control::MOUSE_FILTER_IGNORE);
		n.label->set_clip_text(false);
		n.panel->add_child(n.label);
	}
	layer->add_child(n.panel);
	lua_pushinteger(L, id);
	return 1;
}

static int l_gui_free(lua_State *L) {
	GuiNode *n = node(L, 1);
	int id = (int)luaL_checkinteger(L, 1);
	// Children of this node are freed by Luau first; detach anything left.
	for (int i = n->panel->get_child_count() - 1; i >= 0; i--) {
		Node *c = n->panel->get_child(i);
		if (c != n->label && c != n->edit && c != n->image) {
			n->panel->remove_child(c);
			layer->add_child(c);
		}
	}
	n->panel->get_parent()->remove_child(n->panel);
	n->panel->queue_free();
	*n = GuiNode();
	free_nodes.push_back(id);
	return 0;
}

// gui_parent(id, parent_id or -1)
static int l_gui_parent(lua_State *L) {
	GuiNode *n = node(L, 1);
	int pid = (int)luaL_checkinteger(L, 2);
	Node *target = layer;
	if (pid >= 0) target = node(L, 2)->panel;
	if (n->panel->get_parent() != target) {
		n->panel->get_parent()->remove_child(n->panel);
		target->add_child(n->panel);
	}
	return 0;
}

// gui_rect(id, x, y, w, h, rotation_deg, z, visible, clip)
static int l_gui_rect(lua_State *L) {
	GuiNode *n = node(L, 1);
	Panel *p = n->panel;
	double key[8];
	for (int i = 0; i < 6; i++) key[i] = luaL_checknumber(L, i + 2);
	key[6] = (double)luaL_checkinteger(L, 7);
	key[7] = (lua_toboolean(L, 8) ? 1 : 0) + (lua_toboolean(L, 9) ? 2 : 0);
	if (memcmp(key, n->rect_key, sizeof(key)) == 0) return 0;
	memcpy(n->rect_key, key, sizeof(key));
	p->set_position(Vector2(luaL_checknumber(L, 2), luaL_checknumber(L, 3)));
	p->set_size(Vector2(MAX(0.0, luaL_checknumber(L, 4)), MAX(0.0, luaL_checknumber(L, 5))));
	p->set_pivot_offset(p->get_size() * 0.5);
	p->set_rotation_degrees(luaL_checknumber(L, 6));
	p->set_z_index(CLAMP((int)luaL_checkinteger(L, 7), -4000, 4000));
	p->set_visible(lua_toboolean(L, 8));
	p->set_clip_contents(lua_toboolean(L, 9));
	return 0;
}

// gui_style(id, r,g,b,a, corner_px, border_px, br,bg,bb,ba)
static int l_gui_style(lua_State *L) {
	GuiNode *n = node(L, 1);
	double key[10];
	for (int i = 0; i < 10; i++) key[i] = luaL_checknumber(L, i + 2);
	if (memcmp(key, n->style_key, sizeof(key)) == 0) return 0;
	memcpy(n->style_key, key, sizeof(key));
	Ref<StyleBoxFlat> s = n->style;
	s->set_bg_color(Color(luaL_checknumber(L, 2), luaL_checknumber(L, 3), luaL_checknumber(L, 4), luaL_checknumber(L, 5)));
	s->set_corner_radius_all((int)luaL_checknumber(L, 6));
	int border = (int)luaL_checknumber(L, 7);
	s->set_border_width_all(border);
	s->set_border_color(Color(luaL_checknumber(L, 8), luaL_checknumber(L, 9), luaL_checknumber(L, 10), luaL_checknumber(L, 11)));
	s->set_anti_aliased(true);
	return 0;
}

// gui_text(id, text, size, r,g,b,a, xalign, yalign, wrap, stroke_px, sr,sg,sb,sa)
static int l_gui_text(lua_State *L) {
	GuiNode *n = node(L, 1);
	String text = String::utf8(luaL_checkstring(L, 2));
	int size = MAX(1, (int)luaL_checknumber(L, 3));
	Color c(luaL_checknumber(L, 4), luaL_checknumber(L, 5), luaL_checknumber(L, 6), luaL_checknumber(L, 7));
	int xa = (int)luaL_checkinteger(L, 8), ya = (int)luaL_checkinteger(L, 9);
	bool wrap = lua_isboolean(L, 10) ? lua_toboolean(L, 10) : lua_tonumber(L, 10) != 0;
	int stroke = (int)luaL_checknumber(L, 11);
	Color sc(luaL_checknumber(L, 12), luaL_checknumber(L, 13), luaL_checknumber(L, 14), luaL_checknumber(L, 15));
	String font_path = lua_isstring(L, 16) ? String::utf8(lua_tostring(L, 16)) : String();
	double key[14];
	for (int i = 0; i < 14; i++) key[i] = lua_tonumber(L, i + 3);
	bool same = memcmp(key, n->text_key, sizeof(key)) == 0 && font_path == n->font_path;
	if (n->label && same) {
		if (n->label->get_text() != text) n->label->set_text(text);
		return 0;
	}
	memcpy(n->text_key, key, sizeof(key));
	if (font_path != n->font_path) {
		n->font_path = font_path;
		Ref<Font> f;
		if (!font_path.is_empty()) {
			std::string k = font_path.utf8().get_data();
			auto it = font_cache.find(k);
			if (it != font_cache.end()) f = it->second;
			else {
				if (ResourceLoader::get_singleton()->exists(font_path)) f = ResourceLoader::get_singleton()->load(font_path);
				font_cache[k] = f;
			}
		}
		Control *c = n->label ? (Control *)n->label : (Control *)n->edit;
		if (f.is_valid()) c->add_theme_font_override("font", f);
		else c->remove_theme_font_override("font");
	}
	if (n->label) {
		Label *l = n->label;
		if (l->get_text() != text) l->set_text(text);
		l->add_theme_font_size_override("font_size", size);
		l->add_theme_color_override("font_color", c);
		l->add_theme_constant_override("outline_size", stroke);
		l->add_theme_color_override("font_outline_color", sc);
		l->set_horizontal_alignment(xa == 0 ? HORIZONTAL_ALIGNMENT_LEFT : (xa == 1 ? HORIZONTAL_ALIGNMENT_RIGHT : HORIZONTAL_ALIGNMENT_CENTER));
		l->set_vertical_alignment(ya == 0 ? VERTICAL_ALIGNMENT_TOP : (ya == 2 ? VERTICAL_ALIGNMENT_BOTTOM : VERTICAL_ALIGNMENT_CENTER));
		l->set_autowrap_mode(wrap ? TextServer::AUTOWRAP_WORD_SMART : TextServer::AUTOWRAP_OFF);
	} else if (n->edit) {
		LineEdit *e = n->edit;
		if (!e->has_focus() && e->get_text() != text) e->set_text(text);
		e->add_theme_font_size_override("font_size", size);
		e->add_theme_color_override("font_color", c);
		e->set_horizontal_alignment(xa == 0 ? HORIZONTAL_ALIGNMENT_LEFT : (xa == 1 ? HORIZONTAL_ALIGNMENT_RIGHT : HORIZONTAL_ALIGNMENT_CENTER));
	}
	return 0;
}

static Ref<Texture2D> portrait_texture(const String &path) {
	// A .glb becomes a one-shot rendered portrait (like the original HUD's SubViewport).
	Ref<PackedScene> scene = ResourceLoader::get_singleton()->load(path);
	if (scene.is_null()) return Ref<Texture2D>();
	SubViewport *vp = memnew(SubViewport);
	vp->set_size(Vector2i(128, 128));
	vp->set_use_own_world_3d(true);
	vp->set_transparent_background(true);
	vp->set_update_mode(SubViewport::UPDATE_ONCE);
	RT->add_child(vp);
	Node3D *model = Object::cast_to<Node3D>(scene->instantiate());
	vp->add_child(model);
	TypedArray<Node> players = model->find_children("*", "AnimationPlayer", true, false);
	if (players.size() > 0) {
		AnimationPlayer *ap = Object::cast_to<AnimationPlayer>(players[0]);
		if (ap && ap->has_animation("idle")) { ap->play("idle"); ap->advance(0); }
	}
	String id = path.get_file().get_basename();
	double height = 1.6;
	if (id == "tails") height = 1.35; else if (id == "cream") height = 1.15; else if (id == "eggman") height = 2.1;
	else if (id == "kolossos") height = 2.65; else if (id == "2011x") height = 1.85; else if (id == "tripwire") height = 1.9;
	Camera3D *cam = memnew(Camera3D);
	cam->set_projection(Camera3D::PROJECTION_ORTHOGONAL);
	cam->set_size(height * 0.64);
	vp->add_child(cam);
	cam->set_position(Vector3(0, height * 0.80, 3));
	cam->look_at(Vector3(0, height * 0.77, 0));
	cam->set_current(true);
	DirectionalLight3D *lamp = memnew(DirectionalLight3D);
	lamp->set_rotation_degrees(Vector3(-30, -30, 0));
	lamp->set_param(Light3D::PARAM_ENERGY, 1.5);
	vp->add_child(lamp);
	WorldEnvironment *we = memnew(WorldEnvironment);
	Ref<Environment> env;
	env.instantiate();
	env->set_background(Environment::BG_COLOR);
	env->set_bg_color(Color(0, 0, 0, 0));
	env->set_ambient_source(Environment::AMBIENT_SOURCE_COLOR);
	env->set_ambient_light_color(Color(1, 1, 1));
	env->set_ambient_light_energy(0.6);
	we->set_environment(env);
	vp->add_child(we);
	return vp->get_texture();
}

static Ref<Texture2D> load_texture(const String &path) {
	std::string k = path.utf8().get_data();
	auto it = texture_cache.find(k);
	if (it != texture_cache.end()) return it->second;
	Ref<Texture2D> t;
	String ext = path.get_extension().to_lower();
	if (ext == "glb" || ext == "gltf" || ext == "tscn") t = portrait_texture(path);
	else if (ResourceLoader::get_singleton()->exists(path)) t = ResourceLoader::get_singleton()->load(path);
	else if (FileAccess::file_exists(path)) {
		Ref<Image> img = Image::load_from_file(path);
		if (img.is_valid()) t = ImageTexture::create_from_image(img);
	}
	texture_cache[k] = t;
	return t;
}

// gui_image(id, path, r,g,b,a)  path "" removes the image
static int l_gui_image(lua_State *L) {
	GuiNode *n = node(L, 1);
	String path = String::utf8(luaL_checkstring(L, 2));
	double key[4] = { luaL_checknumber(L, 3), luaL_checknumber(L, 4), luaL_checknumber(L, 5), luaL_checknumber(L, 6) };
	if (path == n->image_path && memcmp(key, n->image_key, sizeof(key)) == 0) return 0;
	memcpy(n->image_key, key, sizeof(key));
	if (path != n->image_path) {
		n->image_path = path;
		Ref<Texture2D> t = path.is_empty() ? Ref<Texture2D>() : load_texture(path);
		if (t.is_valid() && !n->image) {
			n->image = memnew(TextureRect);
			n->image->set_anchors_and_offsets_preset(Control::PRESET_FULL_RECT);
			n->image->set_mouse_filter(Control::MOUSE_FILTER_IGNORE);
			n->image->set_expand_mode(TextureRect::EXPAND_IGNORE_SIZE);
			n->image->set_stretch_mode(TextureRect::STRETCH_SCALE);
			n->panel->add_child(n->image);
			if (n->label) n->panel->move_child(n->image, 0);
		}
		if (n->image) n->image->set_texture(t);
	}
	if (n->image) n->image->set_modulate(Color(key[0], key[1], key[2], key[3]));
	return 0;
}

// render_quality(scale_3d, msaa_on, shadow_atlas, fsr) -> applies 3D render scale, MSAA, shadow atlas size
static int l_render_quality(lua_State *L) {
	Viewport *vp = RT->get_viewport();
	double scale = luaL_checknumber(L, 1);
	vp->set_scaling_3d_scale(scale);
	vp->set_scaling_3d_mode(lua_toboolean(L, 4) ? Viewport::SCALING_3D_MODE_FSR : Viewport::SCALING_3D_MODE_BILINEAR);
	vp->set_msaa_3d(lua_toboolean(L, 2) ? Viewport::MSAA_2X : Viewport::MSAA_DISABLED);
	RenderingServer::get_singleton()->directional_shadow_atlas_set_size((int)luaL_checknumber(L, 3), true);
	return 0;
}

// fps() -> engine frames per second, is_mobile
static int l_fps(lua_State *L) {
	lua_pushnumber(L, Engine::get_singleton()->get_frames_per_second());
	lua_pushboolean(L, OS::get_singleton()->has_feature("mobile"));
	return 2;
}

// gui_textbox(id, placeholder, editable)
static int l_gui_textbox(lua_State *L) {
	GuiNode *n = node(L, 1);
	if (!n->edit) return 0;
	n->edit->set_placeholder(String::utf8(luaL_checkstring(L, 2)));
	n->edit->set_editable(lua_toboolean(L, 3));
	n->edit->set_mouse_filter(Control::MOUSE_FILTER_STOP);
	return 0;
}

static int l_gui_get_text(lua_State *L) {
	GuiNode *n = node(L, 1);
	CharString s = (n->edit ? n->edit->get_text() : (n->label ? n->label->get_text() : String())).utf8();
	lua_pushlstring(L, s.get_data(), s.length());
	return 1;
}

static int l_gui_focus(lua_State *L) {
	GuiNode *n = node(L, 1);
	if (!n->edit) return 0;
	if (lua_toboolean(L, 2)) n->edit->grab_focus();
	else n->edit->release_focus();
	return 0;
}

static int l_gui_focused(lua_State *L) {
	GuiNode *n = node(L, 1);
	lua_pushboolean(L, n->edit && n->edit->has_focus());
	return 1;
}

// Text measurement for TextBounds / TextScaled / AutomaticSize.
static int l_gui_measure(lua_State *L) {
	String text = String::utf8(luaL_checkstring(L, 1));
	int size = MAX(1, (int)luaL_checknumber(L, 2));
	float width = (float)luaL_optnumber(L, 3, -1);
	Ref<Font> font = ThemeDB::get_singleton()->get_fallback_font();
	Vector2 s = width > 0 ? font->get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, size)
						  : font->get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size);
	lua_pushnumber(L, s.x);
	lua_pushnumber(L, s.y);
	return 2;
}

static int l_poll_gui(lua_State *L) {
	lua_createtable(L, (int)gui_events.size(), 0);
	for (size_t i = 0; i < gui_events.size(); i++) {
		lua_pushinteger(L, gui_events[i]);
		lua_rawseti(L, -2, (int)i + 1);
	}
	gui_events.clear();
	return 1;
}

static int l_gui_wants_keyboard(lua_State *L) {
	bool any = false;
	for (auto &n : nodes)
		if (n.alive && n.edit && n.edit->has_focus()) any = true;
	lua_pushboolean(L, any);
	return 1;
}

void close_gui() {
	if (events_obj) {
		memdelete(events_obj);
		events_obj = nullptr;
	}
}

void open_gui(lua_State *L, RobloxRuntime *rt) {
	RT = rt;
	nodes.clear();
	free_nodes.clear();
	layer = nullptr;
	static const luaL_Reg fns[] = {
		{ "gui_new", l_gui_new },
		{ "gui_free", l_gui_free },
		{ "gui_parent", l_gui_parent },
		{ "gui_rect", l_gui_rect },
		{ "gui_style", l_gui_style },
		{ "gui_text", l_gui_text },
		{ "gui_textbox", l_gui_textbox },
		{ "gui_image", l_gui_image },
		{ "render_quality", l_render_quality },
		{ "fps", l_fps },
		{ "gui_get_text", l_gui_get_text },
		{ "gui_focus", l_gui_focus },
		{ "gui_focused", l_gui_focused },
		{ "gui_measure", l_gui_measure },
		{ "poll_gui", l_poll_gui },
		{ "gui_wants_keyboard", l_gui_wants_keyboard },
		{ nullptr, nullptr }
	};
	lua_getglobal(L, "native");
	luaL_register(L, nullptr, fns);
	lua_pop(L, 1);
}

} // namespace rbx
