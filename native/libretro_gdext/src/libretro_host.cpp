#include "libretro_host.h"

#include <algorithm>
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <fstream>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <dlfcn.h>
#endif

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

using namespace godot;

LibretroHost *LibretroHost::s_active_instance = nullptr;

namespace {

struct ScopedActiveInstance {
	LibretroHost *prev = nullptr;
	explicit ScopedActiveInstance(LibretroHost *p_inst, LibretroHost *&p_slot) : prev(p_slot), slot(p_slot) {
		slot = p_inst;
	}
	~ScopedActiveInstance() {
		slot = prev;
	}
	LibretroHost *&slot;
};

} // namespace

LibretroHost::LibretroHost() {
	PackedByteArray initial_px;
	initial_px.resize(4);
	uint8_t *w = initial_px.ptrw();
	w[0] = 0;
	w[1] = 0;
	w[2] = 0;
	w[3] = 255;
	image_ = Image::create_from_data(1, 1, false, Image::FORMAT_RGBA8, initial_px);
	texture_ = ImageTexture::create_from_image(image_);
	frame_width_ = 1;
	frame_height_ = 1;

	av_info_.timing.fps = 60.0;
	av_info_.timing.sample_rate = 44100.0;
	av_info_.geometry.aspect_ratio = 4.0f / 3.0f;

	pending_audio_.reserve(2048);
	current_rewind_audio_.reserve(8192);
}

LibretroHost::~LibretroHost() {
	unload();
}

void LibretroHost::_exit_tree() {
	unload();
}

void LibretroHost::_bind_methods() {
	ClassDB::bind_method(D_METHOD("load_core", "core_path"), &LibretroHost::load_core);
	ClassDB::bind_method(D_METHOD("load_rom", "rom_path"), &LibretroHost::load_rom);
	ClassDB::bind_method(D_METHOD("unload"), &LibretroHost::unload);
	ClassDB::bind_method(D_METHOD("reset"), &LibretroHost::reset);

	ClassDB::bind_method(D_METHOD("is_core_loaded"), &LibretroHost::is_core_loaded);
	ClassDB::bind_method(D_METHOD("is_running"), &LibretroHost::is_running);
	ClassDB::bind_method(D_METHOD("set_paused", "paused"), &LibretroHost::set_paused);
	ClassDB::bind_method(D_METHOD("is_paused"), &LibretroHost::is_paused);
	ClassDB::bind_method(D_METHOD("set_speed_scale", "scale"), &LibretroHost::set_speed_scale);
	ClassDB::bind_method(D_METHOD("get_speed_scale"), &LibretroHost::get_speed_scale);

	ClassDB::bind_method(D_METHOD("step_frame"), &LibretroHost::step_frame);

	ClassDB::bind_method(D_METHOD("get_texture"), &LibretroHost::get_texture);
	ClassDB::bind_method(D_METHOD("get_fps"), &LibretroHost::get_fps);
	ClassDB::bind_method(D_METHOD("get_sample_rate"), &LibretroHost::get_sample_rate);
	ClassDB::bind_method(D_METHOD("get_aspect_ratio"), &LibretroHost::get_aspect_ratio);
	ClassDB::bind_method(D_METHOD("get_core_name"), &LibretroHost::get_core_name);
	ClassDB::bind_method(D_METHOD("get_core_version"), &LibretroHost::get_core_version);
	ClassDB::bind_method(D_METHOD("get_last_error"), &LibretroHost::get_last_error);

	ClassDB::bind_method(D_METHOD("set_directories", "system_dir", "save_dir"), &LibretroHost::set_directories);
	ClassDB::bind_method(D_METHOD("set_button", "port", "button_id", "pressed"), &LibretroHost::set_button);
	ClassDB::bind_method(D_METHOD("set_input_mask", "port", "mask"), &LibretroHost::set_input_mask);
	ClassDB::bind_method(D_METHOD("clear_inputs"), &LibretroHost::clear_inputs);

	ClassDB::bind_method(D_METHOD("set_audio_playback", "playback"), &LibretroHost::set_audio_playback);
	ClassDB::bind_method(D_METHOD("clear_audio_buffer"), &LibretroHost::clear_audio_buffer);
	ClassDB::bind_method(D_METHOD("set_audio_muted", "muted"), &LibretroHost::set_audio_muted);
	ClassDB::bind_method(D_METHOD("is_audio_muted"), &LibretroHost::is_audio_muted);
	ClassDB::bind_method(D_METHOD("get_audio_frames_pushed"), &LibretroHost::get_audio_frames_pushed);
	ClassDB::bind_method(D_METHOD("get_audio_frames_dropped"), &LibretroHost::get_audio_frames_dropped);

	ClassDB::bind_method(D_METHOD("save_state"), &LibretroHost::save_state);
	ClassDB::bind_method(D_METHOD("load_state", "state_data"), &LibretroHost::load_state);

	ClassDB::bind_method(D_METHOD("set_rewind_enabled", "enabled", "max_seconds", "frame_interval"), &LibretroHost::set_rewind_enabled);
	ClassDB::bind_method(D_METHOD("is_rewind_enabled"), &LibretroHost::is_rewind_enabled);
	ClassDB::bind_method(D_METHOD("clear_rewind_buffer"), &LibretroHost::clear_rewind_buffer);
	ClassDB::bind_method(D_METHOD("push_rewind_snapshot"), &LibretroHost::push_rewind_snapshot);
	ClassDB::bind_method(D_METHOD("get_rewind_snapshot_count"), &LibretroHost::get_rewind_snapshot_count);
	ClassDB::bind_method(D_METHOD("get_rewind_interval_seconds"), &LibretroHost::get_rewind_interval_seconds);
	ClassDB::bind_method(D_METHOD("pop_rewind_snapshot", "render_preview"), &LibretroHost::pop_rewind_snapshot);
	ClassDB::bind_method(D_METHOD("pop_rewind_step", "pop_count", "target_audio_sec", "render_preview"), &LibretroHost::pop_rewind_step);

	ClassDB::bind_method(D_METHOD("get_ram_size"), &LibretroHost::get_ram_size);
	ClassDB::bind_method(D_METHOD("read_ram_u8", "address"), &LibretroHost::read_ram_u8);
	ClassDB::bind_method(D_METHOD("write_ram_u8", "address", "value"), &LibretroHost::write_ram_u8);
	ClassDB::bind_method(D_METHOD("read_ram_bytes", "address", "length"), &LibretroHost::read_ram_bytes);

	ADD_SIGNAL(MethodInfo("frame_completed"));
	ADD_SIGNAL(MethodInfo("av_info_changed"));

	BIND_ENUM_CONSTANT(BUTTON_B);
	BIND_ENUM_CONSTANT(BUTTON_Y);
	BIND_ENUM_CONSTANT(BUTTON_SELECT);
	BIND_ENUM_CONSTANT(BUTTON_START);
	BIND_ENUM_CONSTANT(BUTTON_UP);
	BIND_ENUM_CONSTANT(BUTTON_DOWN);
	BIND_ENUM_CONSTANT(BUTTON_LEFT);
	BIND_ENUM_CONSTANT(BUTTON_RIGHT);
	BIND_ENUM_CONSTANT(BUTTON_A);
	BIND_ENUM_CONSTANT(BUTTON_X);
	BIND_ENUM_CONSTANT(BUTTON_L);
	BIND_ENUM_CONSTANT(BUTTON_R);
}

void LibretroHost::_process(double p_delta) {
	if (!game_loaded_ || paused_ || !api_.retro_run) {
		return;
	}

	const double fps = av_info_.timing.fps > 1.0 ? av_info_.timing.fps : 60.0;
	const double frame_time = 1.0 / fps;
	const double clamped_delta = std::min(p_delta, frame_time * 3.0);
	frame_accumulator_ += clamped_delta * speed_scale_;

	const int max_steps = std::max(3, static_cast<int>(speed_scale_ * 3.0) + 1);
	int steps = 0;
	while (frame_accumulator_ >= frame_time && steps < max_steps) {
		step_frame();
		frame_accumulator_ -= frame_time;
		++steps;
	}
}

void *LibretroHost::load_symbol(const char *p_name) {
	if (!core_handle_) {
		return nullptr;
	}
#ifdef _WIN32
	return reinterpret_cast<void *>(GetProcAddress(static_cast<HMODULE>(core_handle_), p_name));
#else
	return dlsym(core_handle_, p_name);
#endif
}

int LibretroHost::load_core(const String &p_core_path) {
	unload();
	last_error_.clear();

	const std::string path_utf8 = p_core_path.utf8().get_data();
#ifdef _WIN32
	core_handle_ = LoadLibraryA(path_utf8.c_str());
	if (!core_handle_) {
		last_error_ = "Failed to load libretro core DLL: " + path_utf8;
		return ERR_CANT_OPEN;
	}
#else
	core_handle_ = dlopen(path_utf8.c_str(), RTLD_LAZY | RTLD_LOCAL);
	if (!core_handle_) {
		const char *err = dlerror();
		last_error_ = std::string("Failed to dlopen core '") + path_utf8 + "': " + (err ? err : "unknown error");
		return ERR_CANT_OPEN;
	}
#endif

#define LOAD_SYM(field)                                                      \
	api_.field = reinterpret_cast<decltype(api_.field)>(load_symbol(#field)); \
	if (!api_.field) {                                                       \
		last_error_ = std::string("Missing required libretro symbol: ") + #field; \
		unload_core_only();                                                  \
		return ERR_INVALID_DATA;                                             \
	}

	LOAD_SYM(retro_init);
	LOAD_SYM(retro_deinit);
	LOAD_SYM(retro_api_version);
	LOAD_SYM(retro_get_system_info);
	LOAD_SYM(retro_get_system_av_info);
	LOAD_SYM(retro_set_environment);
	LOAD_SYM(retro_set_video_refresh);
	LOAD_SYM(retro_set_audio_sample);
	LOAD_SYM(retro_set_audio_sample_batch);
	LOAD_SYM(retro_set_input_poll);
	LOAD_SYM(retro_set_input_state);
	LOAD_SYM(retro_set_controller_port_device);
	LOAD_SYM(retro_reset);
	LOAD_SYM(retro_run);
	LOAD_SYM(retro_serialize_size);
	LOAD_SYM(retro_serialize);
	LOAD_SYM(retro_unserialize);
	LOAD_SYM(retro_load_game);
	LOAD_SYM(retro_unload_game);
	LOAD_SYM(retro_get_memory_data);
	LOAD_SYM(retro_get_memory_size);

#undef LOAD_SYM

	ScopedActiveInstance guard(this, s_active_instance);

	if (api_.retro_api_version() != RETRO_API_VERSION) {
		last_error_ = "Unsupported libretro API version";
		unload_core_only();
		return ERR_INVALID_DATA;
	}

	std::memset(&sys_info_, 0, sizeof(sys_info_));
	api_.retro_get_system_info(&sys_info_);
	core_name_ = sys_info_.library_name ? sys_info_.library_name : "";
	core_version_ = sys_info_.library_version ? sys_info_.library_version : "";

	pixel_format_ = RETRO_PIXEL_FORMAT_0RGB1555;
	memory_maps_.clear();

	api_.retro_set_environment(&LibretroHost::environment_cb);
	api_.retro_set_video_refresh(&LibretroHost::video_refresh_cb);
	api_.retro_set_audio_sample(&LibretroHost::audio_sample_cb);
	api_.retro_set_audio_sample_batch(&LibretroHost::audio_sample_batch_cb);
	api_.retro_set_input_poll(&LibretroHost::input_poll_cb);
	api_.retro_set_input_state(&LibretroHost::input_state_cb);

	api_.retro_init();
	core_initialized_ = true;

	return OK;
}

int LibretroHost::load_rom(const String &p_rom_path) {
	if (!core_initialized_ || !api_.retro_load_game) {
		last_error_ = "Core must be loaded before loading a ROM";
		return ERR_UNCONFIGURED;
	}

	unload_game_only();
	last_error_.clear();

	const std::string rom_utf8 = p_rom_path.utf8().get_data();

	struct retro_game_info info;
	std::memset(&info, 0, sizeof(info));
	info.path = rom_utf8.c_str();

	if (!sys_info_.need_fullpath) {
		std::ifstream file(rom_utf8, std::ios::binary | std::ios::ate);
		if (!file.is_open()) {
			last_error_ = "Failed to open ROM file: " + rom_utf8;
			return ERR_FILE_NOT_FOUND;
		}
		const std::streamsize size = file.tellg();
		if (size <= 0) {
			last_error_ = "ROM file is empty: " + rom_utf8;
			return ERR_FILE_CORRUPT;
		}
		file.seekg(0, std::ios::beg);
		rom_buffer_.resize(static_cast<size_t>(size));
		if (!file.read(reinterpret_cast<char *>(rom_buffer_.data()), size)) {
			rom_buffer_.clear();
			last_error_ = "Failed to read ROM file: " + rom_utf8;
			return ERR_FILE_CANT_READ;
		}
		info.data = rom_buffer_.data();
		info.size = rom_buffer_.size();
	}

	ScopedActiveInstance guard(this, s_active_instance);
	memory_maps_.clear();

	if (!api_.retro_load_game(&info)) {
		rom_buffer_.clear();
		last_error_ = "Core rejected ROM: " + rom_utf8;
		return ERR_CANT_OPEN;
	}

	std::memset(&av_info_, 0, sizeof(av_info_));
	api_.retro_get_system_av_info(&av_info_);
	if (av_info_.timing.fps <= 1.0) {
		av_info_.timing.fps = 60.0;
	}
	if (av_info_.timing.sample_rate <= 1.0) {
		av_info_.timing.sample_rate = 44100.0;
	}

	api_.retro_set_controller_port_device(0, RETRO_DEVICE_JOYPAD);
	api_.retro_set_controller_port_device(1, RETRO_DEVICE_JOYPAD);

	game_loaded_ = true;
	frame_accumulator_ = 0.0;
	audio_frames_pushed_ = 0;
	audio_frames_dropped_ = 0;
	clear_audio_buffer();
	clear_inputs();

	return OK;
}

void LibretroHost::unload_game_only() {
	if (game_loaded_ && api_.retro_unload_game) {
		ScopedActiveInstance guard(this, s_active_instance);
		api_.retro_unload_game();
	}
	game_loaded_ = false;
	rom_buffer_.clear();
	memory_maps_.clear();
	frame_accumulator_ = 0.0;
	clear_audio_buffer();
	clear_rewind_buffer();
}

void LibretroHost::unload_core_only() {
	if (core_initialized_ && api_.retro_deinit) {
		ScopedActiveInstance guard(this, s_active_instance);
		api_.retro_deinit();
	}
	core_initialized_ = false;
	api_ = CoreAPI{};
	core_name_.clear();
	core_version_.clear();
	if (core_handle_) {
#ifdef _WIN32
		FreeLibrary(static_cast<HMODULE>(core_handle_));
#else
		dlclose(core_handle_);
#endif
		core_handle_ = nullptr;
	}
}

void LibretroHost::unload() {
	unload_game_only();
	unload_core_only();
}

void LibretroHost::reset() {
	if (!game_loaded_ || !api_.retro_reset) {
		return;
	}
	ScopedActiveInstance guard(this, s_active_instance);
	api_.retro_reset();
	frame_accumulator_ = 0.0;
	clear_audio_buffer();
	clear_rewind_buffer();
}

bool LibretroHost::is_core_loaded() const {
	return core_initialized_;
}

bool LibretroHost::is_running() const {
	return game_loaded_;
}

void LibretroHost::set_paused(bool p_paused) {
	paused_ = p_paused;
	if (paused_) {
		frame_accumulator_ = 0.0;
		clear_audio_buffer();
	}
}

bool LibretroHost::is_paused() const {
	return paused_;
}

void LibretroHost::set_speed_scale(double p_scale) {
	speed_scale_ = std::clamp(p_scale, 0.05, 8.0);
	frame_accumulator_ = 0.0;
}

double LibretroHost::get_speed_scale() const {
	return speed_scale_;
}

void LibretroHost::step_frame() {
	if (!game_loaded_ || !api_.retro_run) {
		return;
	}
	{
		ScopedActiveInstance guard(this, s_active_instance);
		api_.retro_run();
	}
	flush_audio();
	if (rewind_enabled_) {
		++rewind_frame_counter_;
		if (rewind_frame_counter_ >= rewind_frame_interval_) {
			rewind_frame_counter_ = 0;
			push_rewind_snapshot();
		}
	}
	emit_signal("frame_completed");
}

Ref<ImageTexture> LibretroHost::get_texture() const {
	return texture_;
}

double LibretroHost::get_fps() const {
	return av_info_.timing.fps;
}

double LibretroHost::get_sample_rate() const {
	return av_info_.timing.sample_rate;
}

double LibretroHost::get_aspect_ratio() const {
	if (av_info_.geometry.aspect_ratio > 0.0f) {
		return static_cast<double>(av_info_.geometry.aspect_ratio);
	}
	if (av_info_.geometry.base_height > 0) {
		return static_cast<double>(av_info_.geometry.base_width) / static_cast<double>(av_info_.geometry.base_height);
	}
	return 4.0 / 3.0;
}

String LibretroHost::get_core_name() const {
	return String::utf8(core_name_.c_str());
}

String LibretroHost::get_core_version() const {
	return String::utf8(core_version_.c_str());
}

String LibretroHost::get_last_error() const {
	return String::utf8(last_error_.c_str());
}

void LibretroHost::set_directories(const String &p_system_dir, const String &p_save_dir) {
	system_dir_ = p_system_dir.utf8().get_data();
	save_dir_ = p_save_dir.utf8().get_data();
}

void LibretroHost::set_button(int p_port, int p_button_id, bool p_pressed) {
	if (p_port < 0 || p_port >= 4 || p_button_id < 0 || p_button_id >= 16) {
		return;
	}
	const uint16_t bit = static_cast<uint16_t>(1u << p_button_id);
	if (p_pressed) {
		joypad_state_[p_port] |= bit;
	} else {
		joypad_state_[p_port] &= static_cast<uint16_t>(~bit);
	}
}

void LibretroHost::set_input_mask(int p_port, int p_mask) {
	if (p_port < 0 || p_port >= 4) {
		return;
	}
	joypad_state_[p_port] = static_cast<uint16_t>(p_mask & 0xFFFF);
}

void LibretroHost::clear_inputs() {
	for (int i = 0; i < 4; ++i) {
		joypad_state_[i] = 0;
	}
}

void LibretroHost::set_audio_playback(const Ref<AudioStreamGeneratorPlayback> &p_playback) {
	audio_playback_ = p_playback;
	pending_audio_.clear();
}

void LibretroHost::clear_audio_buffer() {
	// AudioStreamGeneratorPlayback::clear_buffer() fails with ERR_FAIL_COND(active)
	// while the AudioStreamPlayer is playing, so only drop pending staged frames here.
	pending_audio_.clear();
}

void LibretroHost::set_audio_muted(bool p_muted) {
	audio_muted_ = p_muted;
	if (audio_muted_) {
		clear_audio_buffer();
	}
}

bool LibretroHost::is_audio_muted() const {
	return audio_muted_;
}

int64_t LibretroHost::get_audio_frames_pushed() const {
	return audio_frames_pushed_;
}

int64_t LibretroHost::get_audio_frames_dropped() const {
	return audio_frames_dropped_;
}

void LibretroHost::flush_audio() {
	if (pending_audio_.empty()) {
		return;
	}
	// Suppress audio when muted, single-stepping while paused, extreme slow-mo (< 20%), or turbo (> 250%).
	if (audio_muted_ || audio_playback_.is_null() || paused_ || speed_scale_ < 0.2 || speed_scale_ > 2.5) {
		pending_audio_.clear();
		return;
	}

	const int32_t available = audio_playback_->get_frames_available();
	if (available <= 0) {
		audio_frames_dropped_ += static_cast<int64_t>(pending_audio_.size());
		pending_audio_.clear();
		return;
	}

	const size_t src_total = pending_audio_.size();
	if (std::abs(speed_scale_ - 1.0) > 0.01 && src_total >= 2) {
		const size_t desired = std::max<size_t>(1, static_cast<size_t>(static_cast<double>(src_total) / speed_scale_));
		const size_t to_push = std::min(desired, static_cast<size_t>(available));
		if (to_push > 0) {
			audio_chunk_.resize(static_cast<int64_t>(to_push));
			Vector2 *dst = audio_chunk_.ptrw();
			const double step = static_cast<double>(src_total - 1) / static_cast<double>(std::max<size_t>(1, to_push - 1));
			for (size_t i = 0; i < to_push; ++i) {
				const double pos = static_cast<double>(i) * step;
				const size_t idx0 = static_cast<size_t>(pos);
				const size_t idx1 = std::min(idx0 + 1, src_total - 1);
				const float frac = static_cast<float>(pos - static_cast<double>(idx0));
				dst[i] = pending_audio_[idx0].lerp(pending_audio_[idx1], frac);
			}
			audio_playback_->push_buffer(audio_chunk_);
			audio_frames_pushed_ += static_cast<int64_t>(to_push);
		}
		if (desired > to_push) {
			audio_frames_dropped_ += static_cast<int64_t>(desired - to_push);
		}
		pending_audio_.clear();
		return;
	}

	const size_t to_push = std::min(src_total, static_cast<size_t>(available));
	if (to_push > 0) {
		audio_chunk_.resize(static_cast<int64_t>(to_push));
		Vector2 *dst = audio_chunk_.ptrw();
		std::memcpy(dst, pending_audio_.data(), to_push * sizeof(Vector2));
		audio_playback_->push_buffer(audio_chunk_);
		audio_frames_pushed_ += static_cast<int64_t>(to_push);
	}
	if (src_total > to_push) {
		audio_frames_dropped_ += static_cast<int64_t>(src_total - to_push);
	}
	pending_audio_.clear();
}

PackedByteArray LibretroHost::save_state() {
	PackedByteArray out;
	if (!game_loaded_ || !api_.retro_serialize_size || !api_.retro_serialize) {
		return out;
	}
	ScopedActiveInstance guard(this, s_active_instance);
	const size_t size = api_.retro_serialize_size();
	if (size == 0) {
		return out;
	}
	out.resize(static_cast<int64_t>(size));
	if (!api_.retro_serialize(out.ptrw(), size)) {
		out.clear();
	}
	return out;
}

int LibretroHost::load_state(const PackedByteArray &p_state_data) {
	if (!game_loaded_ || !api_.retro_unserialize) {
		return ERR_UNCONFIGURED;
	}
	if (p_state_data.is_empty()) {
		return ERR_INVALID_DATA;
	}
	ScopedActiveInstance guard(this, s_active_instance);
	const bool ok = api_.retro_unserialize(p_state_data.ptr(), static_cast<size_t>(p_state_data.size()));
	if (!ok) {
		last_error_ = "Core failed to unserialize save state";
		return ERR_CANT_OPEN;
	}
	frame_accumulator_ = 0.0;
	clear_audio_buffer();
	return OK;
}

void LibretroHost::set_rewind_enabled(bool p_enabled, double p_max_seconds, int p_frame_interval) {
	rewind_enabled_ = p_enabled;
	rewind_max_seconds_ = std::max(0.0, p_max_seconds);
	rewind_frame_interval_ = std::max(1, p_frame_interval);
	rewind_frame_counter_ = 0;
	if (!rewind_enabled_) {
		clear_rewind_buffer();
	}
}

bool LibretroHost::is_rewind_enabled() const {
	return rewind_enabled_;
}

void LibretroHost::clear_rewind_buffer() {
	rewind_buffer_.clear();
	current_rewind_audio_.clear();
	rewind_memory_bytes_ = 0;
	rewind_frame_counter_ = 0;
}

bool LibretroHost::push_rewind_snapshot() {
	if (!game_loaded_ || !api_.retro_serialize_size || !api_.retro_serialize) {
		return false;
	}
	ScopedActiveInstance guard(this, s_active_instance);
	const size_t size = api_.retro_serialize_size();
	if (size == 0) {
		return false;
	}
	RewindSnapshot snap;
	snap.state.resize(size);
	if (!api_.retro_serialize(snap.state.data(), size)) {
		return false;
	}
	snap.audio = std::move(current_rewind_audio_);
	current_rewind_audio_.clear();
	current_rewind_audio_.reserve(8192);

	rewind_memory_bytes_ += snap.state.size() + snap.audio.size() * sizeof(int16_t);
	rewind_buffer_.push_back(std::move(snap));

	const double fps = av_info_.timing.fps > 1.0 ? av_info_.timing.fps : 60.0;
	const double interval_sec = static_cast<double>(rewind_frame_interval_) / fps;
	const size_t max_snaps = std::max<size_t>(2, static_cast<size_t>(rewind_max_seconds_ / std::max(0.001, interval_sec)) + 2);
	constexpr size_t kMaxRewindMemoryBytes = 128u * 1024u * 1024u;

	while (rewind_buffer_.size() > max_snaps || (rewind_memory_bytes_ > kMaxRewindMemoryBytes && rewind_buffer_.size() > 2)) {
		const auto &oldest = rewind_buffer_.front();
		rewind_memory_bytes_ -= oldest.state.size() + oldest.audio.size() * sizeof(int16_t);
		rewind_buffer_.pop_front();
	}
	return true;
}

int LibretroHost::get_rewind_snapshot_count() const {
	return static_cast<int>(rewind_buffer_.size());
}

double LibretroHost::get_rewind_interval_seconds() const {
	const double fps = av_info_.timing.fps > 1.0 ? av_info_.timing.fps : 60.0;
	return static_cast<double>(rewind_frame_interval_) / fps;
}

bool LibretroHost::pop_rewind_snapshot(bool p_render_preview) {
	return pop_rewind_step(1, 0.0, p_render_preview) > 0;
}

int LibretroHost::pop_rewind_step(int p_pop_count, double p_target_audio_sec, bool p_render_preview) {
	if (!game_loaded_ || !api_.retro_unserialize || p_pop_count <= 0 || rewind_buffer_.empty()) {
		return 0;
	}

	std::vector<int16_t> reversed_pcm;
	RewindSnapshot target_snap;
	int popped = 0;

	// If we have un-snapshotted audio from the last 1-2 frames before rewind triggered, include it first.
	if (!current_rewind_audio_.empty()) {
		const size_t frames = current_rewind_audio_.size() / 2;
		reversed_pcm.reserve(frames * 2);
		for (size_t i = frames; i > 0; --i) {
			reversed_pcm.push_back(current_rewind_audio_[(i - 1) * 2]);
			reversed_pcm.push_back(current_rewind_audio_[(i - 1) * 2 + 1]);
		}
		current_rewind_audio_.clear();
	}

	for (int k = 0; k < p_pop_count && !rewind_buffer_.empty(); ++k) {
		RewindSnapshot snap = std::move(rewind_buffer_.back());
		rewind_memory_bytes_ -= snap.state.size() + snap.audio.size() * sizeof(int16_t);
		rewind_buffer_.pop_back();

		const size_t frames = snap.audio.size() / 2;
		if (frames > 0) {
			reversed_pcm.reserve(reversed_pcm.size() + frames * 2);
			for (size_t i = frames; i > 0; --i) {
				reversed_pcm.push_back(snap.audio[(i - 1) * 2]);
				reversed_pcm.push_back(snap.audio[(i - 1) * 2 + 1]);
			}
		}

		target_snap = std::move(snap);
		++popped;
	}

	if (popped == 0 || target_snap.state.empty()) {
		return 0;
	}

	// Push linearly-resampled reversed stereo audio into Godot's AudioStreamGeneratorPlayback.
	if (p_target_audio_sec > 0.0 && !audio_muted_ && audio_playback_.is_valid()) {
		const size_t src_frames = reversed_pcm.size() / 2;
		if (src_frames >= 2) {
			const double rate = av_info_.timing.sample_rate > 1.0 ? av_info_.timing.sample_rate : 44100.0;
			const int32_t desired = std::max<int32_t>(1, static_cast<int32_t>(rate * p_target_audio_sec));
			const int32_t available = audio_playback_->get_frames_available();
			const int32_t out_frames = std::min(desired, available);
			if (out_frames > 0) {
				audio_chunk_.resize(out_frames);
				Vector2 *dst = audio_chunk_.ptrw();
				constexpr float kGain = 0.85f / 32768.0f;
				const double step = static_cast<double>(src_frames - 1) / static_cast<double>(std::max<int32_t>(1, out_frames - 1));
				for (int32_t i = 0; i < out_frames; ++i) {
					const double pos = static_cast<double>(i) * step;
					const size_t idx0 = static_cast<size_t>(pos);
					const size_t idx1 = std::min(idx0 + 1, src_frames - 1);
					const float frac = static_cast<float>(pos - static_cast<double>(idx0));
					const float l0 = static_cast<float>(reversed_pcm[idx0 * 2]);
					const float r0 = static_cast<float>(reversed_pcm[idx0 * 2 + 1]);
					const float l1 = static_cast<float>(reversed_pcm[idx1 * 2]);
					const float r1 = static_cast<float>(reversed_pcm[idx1 * 2 + 1]);
					dst[i] = Vector2(
							(l0 + (l1 - l0) * frac) * kGain,
							(r0 + (r1 - r0) * frac) * kGain);
				}
				audio_playback_->push_buffer(audio_chunk_);
				audio_frames_pushed_ += static_cast<int64_t>(out_frames);
			}
		}
	}

	ScopedActiveInstance guard(this, s_active_instance);
	if (!api_.retro_unserialize(target_snap.state.data(), target_snap.state.size())) {
		return 0;
	}

	if (p_render_preview && api_.retro_run) {
		const bool prev_muted = audio_muted_;
		const bool prev_suppressed = rewind_capture_suppressed_;
		audio_muted_ = true;
		rewind_capture_suppressed_ = true;
		api_.retro_run();
		pending_audio_.clear();
		audio_muted_ = prev_muted;
		rewind_capture_suppressed_ = prev_suppressed;
		api_.retro_unserialize(target_snap.state.data(), target_snap.state.size());
	}

	frame_accumulator_ = 0.0;
	pending_audio_.clear();
	return popped;
}

int LibretroHost::get_ram_size() {
	if (!game_loaded_ || !api_.retro_get_memory_size) {
		return 0;
	}
	ScopedActiveInstance guard(this, s_active_instance);
	return static_cast<int>(api_.retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM));
}

uint8_t *LibretroHost::resolve_ram_ptr(int64_t p_address) {
	if (!game_loaded_ || p_address < 0) {
		return nullptr;
	}

	uint8_t *sys_ram = nullptr;
	size_t sys_ram_size = 0;
	if (api_.retro_get_memory_data && api_.retro_get_memory_size) {
		sys_ram_size = api_.retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM);
		sys_ram = static_cast<uint8_t *>(api_.retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM));
		if (sys_ram && static_cast<size_t>(p_address) < sys_ram_size) {
			return sys_ram + p_address;
		}
	}

	// Libretro memory maps (exact retro_memory_descriptor emu_to_host resolution)
	const size_t addr = static_cast<size_t>(p_address);
	for (const MemoryRegion &region : memory_maps_) {
		if (!region.ptr) {
			continue;
		}
		bool matched = false;
		if (region.select != 0) {
			matched = (((addr ^ region.start) & region.select) == 0);
		} else if (region.len > 0) {
			matched = (addr >= region.start && addr < region.start + region.len);
		}
		if (!matched) {
			continue;
		}

		size_t rel = addr - region.start;
		size_t mask = region.disconnect;
		while (mask != 0) {
			const size_t below = (mask - 1) & ~mask;
			rel = (rel & below) | ((rel >> 1) & ~below);
			mask = (mask & (mask - 1)) >> 1;
		}
		while (region.len != 0 && rel >= region.len) {
			size_t top = rel;
			while (top & (top - 1)) {
				top &= (top - 1);
			}
			rel &= ~top;
		}
		uint8_t *base = static_cast<uint8_t *>(region.ptr) + region.offset;
		return base + rel;
	}

	// Fallback for 24-bit SNES WRAM bank addresses ($7E0000-$7FFFFF) -> 128 KB WRAM.
	if (sys_ram && sys_ram_size == 0x20000 && addr >= 0x7E0000 && addr < 0x800000) {
		return sys_ram + (addr - 0x7E0000);
	}

	return nullptr;
}

int LibretroHost::read_ram_u8(int64_t p_address) {
	if (!game_loaded_ || p_address < 0) {
		return -1;
	}
	ScopedActiveInstance guard(this, s_active_instance);
	uint8_t *ptr = resolve_ram_ptr(p_address);
	return ptr ? static_cast<int>(*ptr) : -1;
}

bool LibretroHost::write_ram_u8(int64_t p_address, int p_value) {
	if (!game_loaded_ || p_address < 0) {
		return false;
	}
	ScopedActiveInstance guard(this, s_active_instance);
	uint8_t *ptr = resolve_ram_ptr(p_address);
	if (!ptr) {
		return false;
	}
	*ptr = static_cast<uint8_t>(p_value & 0xFF);
	return true;
}

PackedByteArray LibretroHost::read_ram_bytes(int64_t p_address, int p_length) {
	PackedByteArray out;
	if (!game_loaded_ || p_address < 0 || p_length <= 0) {
		return out;
	}
	out.resize(p_length);
	uint8_t *dst = out.ptrw();

	// Fast path: bulk memcpy directly from RETRO_MEMORY_SYSTEM_RAM when in range.
	if (api_.retro_get_memory_data && api_.retro_get_memory_size) {
		ScopedActiveInstance guard(this, s_active_instance);
		const size_t sys_size = api_.retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM);
		const uint8_t *sys_ram = static_cast<const uint8_t *>(api_.retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM));
		if (sys_ram && static_cast<size_t>(p_address) + static_cast<size_t>(p_length) <= sys_size) {
			std::memcpy(dst, sys_ram + p_address, static_cast<size_t>(p_length));
			return out;
		}
	}

	for (int i = 0; i < p_length; ++i) {
		const int val = read_ram_u8(p_address + i);
		if (val < 0) {
			out.resize(i);
			break;
		}
		dst[i] = static_cast<uint8_t>(val);
	}
	return out;
}

bool LibretroHost::handle_environment(unsigned p_cmd, void *p_data) {
	switch (p_cmd) {
		case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: {
			if (!p_data) {
				return false;
			}
			const auto fmt = *static_cast<const enum retro_pixel_format *>(p_data);
			if (fmt == RETRO_PIXEL_FORMAT_0RGB1555 || fmt == RETRO_PIXEL_FORMAT_XRGB8888 || fmt == RETRO_PIXEL_FORMAT_RGB565) {
				pixel_format_ = fmt;
				return true;
			}
			return false;
		}
		case RETRO_ENVIRONMENT_GET_CAN_DUPE: {
			if (p_data) {
				*static_cast<bool *>(p_data) = true;
			}
			return true;
		}
		case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
		case RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIRECTORY: {
			if (p_data) {
				*static_cast<const char **>(p_data) = system_dir_.empty() ? nullptr : system_dir_.c_str();
			}
			return true;
		}
		case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY: {
			if (p_data) {
				*static_cast<const char **>(p_data) = save_dir_.empty() ? nullptr : save_dir_.c_str();
			}
			return true;
		}
		case RETRO_ENVIRONMENT_GET_LOG_INTERFACE: {
			if (p_data) {
				auto *cb = static_cast<struct retro_log_callback *>(p_data);
				cb->log = &LibretroHost::log_printf_cb;
			}
			return true;
		}
		case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE: {
			if (p_data) {
				*static_cast<bool *>(p_data) = false;
			}
			return true;
		}
		case RETRO_ENVIRONMENT_GET_VARIABLE: {
			if (p_data) {
				auto *var = static_cast<struct retro_variable *>(p_data);
				var->value = nullptr;
			}
			return false;
		}
		case RETRO_ENVIRONMENT_SET_GEOMETRY: {
			if (p_data) {
				av_info_.geometry = *static_cast<const struct retro_game_geometry *>(p_data);
			}
			return true;
		}
		case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO: {
			if (p_data) {
				av_info_ = *static_cast<const struct retro_system_av_info *>(p_data);
				if (av_info_.timing.fps <= 1.0) {
					av_info_.timing.fps = 60.0;
				}
				if (av_info_.timing.sample_rate <= 1.0) {
					av_info_.timing.sample_rate = 44100.0;
				}
				call_deferred("emit_signal", "av_info_changed");
			}
			return true;
		}
		case RETRO_ENVIRONMENT_SET_MEMORY_MAPS: {
			if (!p_data) {
				return false;
			}
			const auto *maps = static_cast<const struct retro_memory_map *>(p_data);
			memory_maps_.clear();
			memory_maps_.reserve(maps->num_descriptors);
			for (unsigned i = 0; i < maps->num_descriptors; ++i) {
				const auto &d = maps->descriptors[i];
				MemoryRegion region;
				region.ptr = d.ptr;
				region.offset = d.offset;
				region.start = d.start;
				region.select = d.select;
				region.disconnect = d.disconnect;
				region.len = d.len;
				memory_maps_.push_back(region);
			}
			return true;
		}
		case RETRO_ENVIRONMENT_GET_OVERSCAN: {
			if (p_data) {
				*static_cast<bool *>(p_data) = false;
			}
			return true;
		}
		case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS: {
			return true;
		}
		case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
		case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
		case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
		case RETRO_ENVIRONMENT_SET_VARIABLES: {
			return true;
		}
		default:
			return false;
	}
}

void LibretroHost::handle_video_refresh(const void *p_data, unsigned p_width, unsigned p_height, size_t p_pitch) {
	if (!p_data || p_width == 0 || p_height == 0) {
		return;
	}

	const int w = static_cast<int>(p_width);
	const int h = static_cast<int>(p_height);
	const int64_t required_bytes = static_cast<int64_t>(w) * static_cast<int64_t>(h) * 4;
	if (rgba_buffer_.size() != required_bytes) {
		rgba_buffer_.resize(required_bytes);
	}

	uint8_t *dst = rgba_buffer_.ptrw();
	const uint8_t *src_bytes = static_cast<const uint8_t *>(p_data);

	if (pixel_format_ == RETRO_PIXEL_FORMAT_XRGB8888) {
		for (int y = 0; y < h; ++y) {
			const uint32_t *row = reinterpret_cast<const uint32_t *>(src_bytes + static_cast<size_t>(y) * p_pitch);
			uint8_t *out = dst + static_cast<size_t>(y) * static_cast<size_t>(w) * 4;
			for (int x = 0; x < w; ++x) {
				const uint32_t px = row[x];
				out[0] = static_cast<uint8_t>((px >> 16) & 0xFF);
				out[1] = static_cast<uint8_t>((px >> 8) & 0xFF);
				out[2] = static_cast<uint8_t>(px & 0xFF);
				out[3] = 255;
				out += 4;
			}
		}
	} else if (pixel_format_ == RETRO_PIXEL_FORMAT_RGB565) {
		for (int y = 0; y < h; ++y) {
			const uint16_t *row = reinterpret_cast<const uint16_t *>(src_bytes + static_cast<size_t>(y) * p_pitch);
			uint8_t *out = dst + static_cast<size_t>(y) * static_cast<size_t>(w) * 4;
			for (int x = 0; x < w; ++x) {
				const uint16_t px = row[x];
				const uint8_t r5 = static_cast<uint8_t>((px >> 11) & 0x1F);
				const uint8_t g6 = static_cast<uint8_t>((px >> 5) & 0x3F);
				const uint8_t b5 = static_cast<uint8_t>(px & 0x1F);
				out[0] = static_cast<uint8_t>((r5 << 3) | (r5 >> 2));
				out[1] = static_cast<uint8_t>((g6 << 2) | (g6 >> 4));
				out[2] = static_cast<uint8_t>((b5 << 3) | (b5 >> 2));
				out[3] = 255;
				out += 4;
			}
		}
	} else {
		// RETRO_PIXEL_FORMAT_0RGB1555
		for (int y = 0; y < h; ++y) {
			const uint16_t *row = reinterpret_cast<const uint16_t *>(src_bytes + static_cast<size_t>(y) * p_pitch);
			uint8_t *out = dst + static_cast<size_t>(y) * static_cast<size_t>(w) * 4;
			for (int x = 0; x < w; ++x) {
				const uint16_t px = row[x];
				const uint8_t r5 = static_cast<uint8_t>((px >> 10) & 0x1F);
				const uint8_t g5 = static_cast<uint8_t>((px >> 5) & 0x1F);
				const uint8_t b5 = static_cast<uint8_t>(px & 0x1F);
				out[0] = static_cast<uint8_t>((r5 << 3) | (r5 >> 2));
				out[1] = static_cast<uint8_t>((g5 << 3) | (g5 >> 2));
				out[2] = static_cast<uint8_t>((b5 << 3) | (b5 >> 2));
				out[3] = 255;
				out += 4;
			}
		}
	}

	if (w != frame_width_ || h != frame_height_ || image_.is_null()) {
		frame_width_ = w;
		frame_height_ = h;
		image_ = Image::create_from_data(w, h, false, Image::FORMAT_RGBA8, rgba_buffer_);
		if (texture_.is_null()) {
			texture_ = ImageTexture::create_from_image(image_);
		} else {
			texture_->set_image(image_);
		}
	} else {
		image_->set_data(w, h, false, Image::FORMAT_RGBA8, rgba_buffer_);
		texture_->update(image_);
	}
}

void LibretroHost::handle_audio_sample(int16_t p_left, int16_t p_right) {
	if (rewind_enabled_ && !rewind_capture_suppressed_) {
		current_rewind_audio_.push_back(p_left);
		current_rewind_audio_.push_back(p_right);
	}
	if (audio_muted_ || audio_playback_.is_null()) {
		return;
	}
	constexpr float kInvInt16 = 1.0f / 32768.0f;
	pending_audio_.emplace_back(static_cast<float>(p_left) * kInvInt16, static_cast<float>(p_right) * kInvInt16);
}

size_t LibretroHost::handle_audio_sample_batch(const int16_t *p_data, size_t p_frames) {
	if (!p_data || p_frames == 0) {
		return p_frames;
	}
	if (rewind_enabled_ && !rewind_capture_suppressed_) {
		const size_t prev_sz = current_rewind_audio_.size();
		current_rewind_audio_.resize(prev_sz + p_frames * 2);
		std::memcpy(current_rewind_audio_.data() + prev_sz, p_data, p_frames * 2 * sizeof(int16_t));
	}
	if (audio_muted_ || audio_playback_.is_null()) {
		return p_frames;
	}
	constexpr float kInvInt16 = 1.0f / 32768.0f;
	const size_t old_size = pending_audio_.size();
	pending_audio_.resize(old_size + p_frames);
	Vector2 *dst = pending_audio_.data() + old_size;
	for (size_t i = 0; i < p_frames; ++i) {
		dst[i] = Vector2(
				static_cast<float>(p_data[i * 2]) * kInvInt16,
				static_cast<float>(p_data[i * 2 + 1]) * kInvInt16);
	}
	return p_frames;
}

void LibretroHost::handle_input_poll() {
	// Inputs are pushed from Godot via set_button() / set_input_mask().
}

int16_t LibretroHost::handle_input_state(unsigned p_port, unsigned p_device, unsigned p_index, unsigned p_id) {
	if (p_port >= 4 || p_index != 0) {
		return 0;
	}
	if ((p_device & RETRO_DEVICE_MASK) != RETRO_DEVICE_JOYPAD) {
		return 0;
	}
	if (p_id == RETRO_DEVICE_ID_JOYPAD_MASK) {
		return static_cast<int16_t>(joypad_state_[p_port]);
	}
	if (p_id < 16) {
		return (joypad_state_[p_port] & static_cast<uint16_t>(1u << p_id)) ? 1 : 0;
	}
	return 0;
}

bool RETRO_CALLCONV LibretroHost::environment_cb(unsigned p_cmd, void *p_data) {
	return s_active_instance ? s_active_instance->handle_environment(p_cmd, p_data) : false;
}

void RETRO_CALLCONV LibretroHost::video_refresh_cb(const void *p_data, unsigned p_width, unsigned p_height, size_t p_pitch) {
	if (s_active_instance) {
		s_active_instance->handle_video_refresh(p_data, p_width, p_height, p_pitch);
	}
}

void RETRO_CALLCONV LibretroHost::audio_sample_cb(int16_t p_left, int16_t p_right) {
	if (s_active_instance) {
		s_active_instance->handle_audio_sample(p_left, p_right);
	}
}

size_t RETRO_CALLCONV LibretroHost::audio_sample_batch_cb(const int16_t *p_data, size_t p_frames) {
	return s_active_instance ? s_active_instance->handle_audio_sample_batch(p_data, p_frames) : p_frames;
}

void RETRO_CALLCONV LibretroHost::input_poll_cb() {
	if (s_active_instance) {
		s_active_instance->handle_input_poll();
	}
}

int16_t RETRO_CALLCONV LibretroHost::input_state_cb(unsigned p_port, unsigned p_device, unsigned p_index, unsigned p_id) {
	return s_active_instance ? s_active_instance->handle_input_state(p_port, p_device, p_index, p_id) : 0;
}

void RETRO_CALLCONV LibretroHost::log_printf_cb(enum retro_log_level p_level, const char *p_fmt, ...) {
	if (p_level < RETRO_LOG_WARN || !p_fmt) {
		return;
	}
	char buf[1024];
	va_list args;
	va_start(args, p_fmt);
	std::vsnprintf(buf, sizeof(buf), p_fmt, args);
	va_end(args);

	const String msg = String("[Libretro] ") + String::utf8(buf).strip_edges();
	if (p_level >= RETRO_LOG_ERROR) {
		UtilityFunctions::push_error(msg);
	} else {
		UtilityFunctions::push_warning(msg);
	}
}
