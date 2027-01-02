#pragma once

#include "libretro.h"

#include <cstdint>
#include <deque>
#include <string>
#include <vector>

#include <godot_cpp/classes/audio_stream_generator_playback.hpp>
#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/image_texture.hpp>
#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector2.hpp>

namespace godot {

class LibretroHost : public Node {
	GDCLASS(LibretroHost, Node)

public:
	enum Button {
		BUTTON_B = RETRO_DEVICE_ID_JOYPAD_B,
		BUTTON_Y = RETRO_DEVICE_ID_JOYPAD_Y,
		BUTTON_SELECT = RETRO_DEVICE_ID_JOYPAD_SELECT,
		BUTTON_START = RETRO_DEVICE_ID_JOYPAD_START,
		BUTTON_UP = RETRO_DEVICE_ID_JOYPAD_UP,
		BUTTON_DOWN = RETRO_DEVICE_ID_JOYPAD_DOWN,
		BUTTON_LEFT = RETRO_DEVICE_ID_JOYPAD_LEFT,
		BUTTON_RIGHT = RETRO_DEVICE_ID_JOYPAD_RIGHT,
		BUTTON_A = RETRO_DEVICE_ID_JOYPAD_A,
		BUTTON_X = RETRO_DEVICE_ID_JOYPAD_X,
		BUTTON_L = RETRO_DEVICE_ID_JOYPAD_L,
		BUTTON_R = RETRO_DEVICE_ID_JOYPAD_R,
	};

	LibretroHost();
	~LibretroHost() override;

	void _process(double p_delta) override;
	void _exit_tree() override;

	int load_core(const String &p_core_path);
	int load_rom(const String &p_rom_path);
	void unload();
	void reset();

	bool is_core_loaded() const;
	bool is_running() const;
	void set_paused(bool p_paused);
	bool is_paused() const;
	void set_speed_scale(double p_scale);
	double get_speed_scale() const;

	void step_frame();

	Ref<ImageTexture> get_texture() const;
	double get_fps() const;
	double get_sample_rate() const;
	double get_aspect_ratio() const;
	String get_core_name() const;
	String get_core_version() const;
	String get_last_error() const;

	void set_directories(const String &p_system_dir, const String &p_save_dir);
	void set_button(int p_port, int p_button_id, bool p_pressed);
	void set_input_mask(int p_port, int p_mask);
	void clear_inputs();

	void set_audio_playback(const Ref<AudioStreamGeneratorPlayback> &p_playback);
	void clear_audio_buffer();
	void set_audio_muted(bool p_muted);
	bool is_audio_muted() const;
	int64_t get_audio_frames_pushed() const;
	int64_t get_audio_frames_dropped() const;

	PackedByteArray save_state();
	int load_state(const PackedByteArray &p_state_data);

	void set_rewind_enabled(bool p_enabled, double p_max_seconds, int p_frame_interval);
	bool is_rewind_enabled() const;
	void clear_rewind_buffer();
	bool push_rewind_snapshot();
	int get_rewind_snapshot_count() const;
	double get_rewind_interval_seconds() const;
	bool pop_rewind_snapshot(bool p_render_preview);
	int pop_rewind_step(int p_pop_count, double p_target_audio_sec, bool p_render_preview);

	int get_ram_size();
	int read_ram_u8(int64_t p_address);
	bool write_ram_u8(int64_t p_address, int p_value);
	PackedByteArray read_ram_bytes(int64_t p_address, int p_length);

protected:
	static void _bind_methods();

private:
	struct CoreAPI {
		void (*retro_init)(void) = nullptr;
		void (*retro_deinit)(void) = nullptr;
		unsigned (*retro_api_version)(void) = nullptr;
		void (*retro_get_system_info)(struct retro_system_info *) = nullptr;
		void (*retro_get_system_av_info)(struct retro_system_av_info *) = nullptr;
		void (*retro_set_environment)(retro_environment_t) = nullptr;
		void (*retro_set_video_refresh)(retro_video_refresh_t) = nullptr;
		void (*retro_set_audio_sample)(retro_audio_sample_t) = nullptr;
		void (*retro_set_audio_sample_batch)(retro_audio_sample_batch_t) = nullptr;
		void (*retro_set_input_poll)(retro_input_poll_t) = nullptr;
		void (*retro_set_input_state)(retro_input_state_t) = nullptr;
		void (*retro_set_controller_port_device)(unsigned, unsigned) = nullptr;
		void (*retro_reset)(void) = nullptr;
		void (*retro_run)(void) = nullptr;
		size_t (*retro_serialize_size)(void) = nullptr;
		bool (*retro_serialize)(void *, size_t) = nullptr;
		bool (*retro_unserialize)(const void *, size_t) = nullptr;
		bool (*retro_load_game)(const struct retro_game_info *) = nullptr;
		void (*retro_unload_game)(void) = nullptr;
		void *(*retro_get_memory_data)(unsigned) = nullptr;
		size_t (*retro_get_memory_size)(unsigned) = nullptr;
	};

	struct MemoryRegion {
		void *ptr = nullptr;
		size_t offset = 0;
		size_t start = 0;
		size_t select = 0;
		size_t disconnect = 0;
		size_t len = 0;
	};

	static LibretroHost *s_active_instance;

	void *core_handle_ = nullptr;
	CoreAPI api_{};
	bool core_initialized_ = false;
	bool game_loaded_ = false;
	bool paused_ = false;
	double speed_scale_ = 1.0;

	enum retro_pixel_format pixel_format_ = RETRO_PIXEL_FORMAT_0RGB1555;
	struct retro_system_info sys_info_{};
	struct retro_system_av_info av_info_{};

	std::string system_dir_;
	std::string save_dir_;
	std::string core_name_;
	std::string core_version_;
	std::string last_error_;
	std::vector<uint8_t> rom_buffer_;
	std::vector<MemoryRegion> memory_maps_;

	uint16_t joypad_state_[4] = { 0, 0, 0, 0 };

	int frame_width_ = 0;
	int frame_height_ = 0;
	PackedByteArray rgba_buffer_;
	Ref<Image> image_;
	Ref<ImageTexture> texture_;

	double frame_accumulator_ = 0.0;

	Ref<AudioStreamGeneratorPlayback> audio_playback_;
	std::vector<Vector2> pending_audio_;
	PackedVector2Array audio_chunk_;
	bool audio_muted_ = false;
	int64_t audio_frames_pushed_ = 0;
	int64_t audio_frames_dropped_ = 0;

	struct RewindSnapshot {
		std::vector<uint8_t> state;
		std::vector<int16_t> audio;
	};

	bool rewind_enabled_ = false;
	bool rewind_capture_suppressed_ = false;
	double rewind_max_seconds_ = 0.0;
	int rewind_frame_interval_ = 3;
	int rewind_frame_counter_ = 0;
	size_t rewind_memory_bytes_ = 0;
	std::vector<int16_t> current_rewind_audio_;
	std::deque<RewindSnapshot> rewind_buffer_;

	void flush_audio();
	void unload_game_only();
	void unload_core_only();
	void *load_symbol(const char *p_name);

	bool handle_environment(unsigned p_cmd, void *p_data);
	uint8_t *resolve_ram_ptr(int64_t p_address);
	void handle_video_refresh(const void *p_data, unsigned p_width, unsigned p_height, size_t p_pitch);
	void handle_audio_sample(int16_t p_left, int16_t p_right);
	size_t handle_audio_sample_batch(const int16_t *p_data, size_t p_frames);
	void handle_input_poll();
	int16_t handle_input_state(unsigned p_port, unsigned p_device, unsigned p_index, unsigned p_id);

	static bool RETRO_CALLCONV environment_cb(unsigned p_cmd, void *p_data);
	static void RETRO_CALLCONV video_refresh_cb(const void *p_data, unsigned p_width, unsigned p_height, size_t p_pitch);
	static void RETRO_CALLCONV audio_sample_cb(int16_t p_left, int16_t p_right);
	static size_t RETRO_CALLCONV audio_sample_batch_cb(const int16_t *p_data, size_t p_frames);
	static void RETRO_CALLCONV input_poll_cb();
	static int16_t RETRO_CALLCONV input_state_cb(unsigned p_port, unsigned p_device, unsigned p_index, unsigned p_id);
	static void RETRO_CALLCONV log_printf_cb(enum retro_log_level p_level, const char *p_fmt, ...);
};

} // namespace godot

VARIANT_ENUM_CAST(godot::LibretroHost::Button);
