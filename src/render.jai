MAX_DELTA_TIME :: 0.2;
FONT_SIZE :: 24;

INPUT_FIELD_HEIGHT :: 50;
UI_PADDING :: 10;
INPUT_FIELD_COLOR :: Vector4.{0.1, 0.1, 0.1, 1};

window : Window_Type;
window_width, window_height := 1200, 600;
window_name := "Auto youtube downloader thingy";

font : *Simp.Dynamic_Font;

TextInfo :: struct {
    contents : string;
    x, y : int;
    color : Vector4;
}

init_rendering :: () {
    #if OS == .WINDOWS {
        #import "Windows";

        SetProcessDPIAware();
        timeBeginPeriod(1);
    }

    window = create_window(window_width, window_height, window_name);
    Simp.set_render_target(window);

    wglSwapIntervalEXT(-1);

    init_font();
}

render :: () {
    Simp.clear_render_target(0, 0, 0, 0);

    draw_link_input_field();
    draw_playlist_status();
}

refresh_window :: (window_to_refresh : Window_Type, new_width : int, new_height : int) {
    window_width = new_width;
    window_height = new_height;

    Simp.update_window(window_to_refresh);
}

get_text_width :: inline (text : string) -> s64 {
    return Simp.prepare_text(font, text);
}

#scope_file

init_font :: () {
    font = Simp.get_font_at_size(ASSET_DIRECTORY, "Molot.otf", FONT_SIZE);

    assert(font != null);
}

draw_text :: (using text_info : TextInfo) {
    if !contents {
        return;
    }
    
    Simp.draw_text(font, x, y, contents, color);
}

draw_link_input_field :: () {
    actual_font_size := get_actual_font_size(font);

    y := window_height - UI_PADDING - actual_font_size;

    x0, y0, x1, y1 : float;
    text_width : s64;

    input_field_header : TextInfo;
    input_field_header.contents = get_input_field_header_text();
    input_field_header.color = .{1, 1, 1, 1};
    text_width = get_text_width(input_field_header.contents);
    input_field_header.x = (window_width - text_width) / 2;
    input_field_header.y = y;
    draw_text(input_field_header);

    y -= UI_PADDING;

    if !global_state.auto_mode_enabled {
        x0 = xx (UI_PADDING);
        y0 = xx (y - INPUT_FIELD_HEIGHT);
        x1 = xx (window_width - UI_PADDING);
        y1 = xx y;
        Simp.immediate_quad(x0, y0, x1, y1, INPUT_FIELD_COLOR);

        if global_state.active_link_text {
            link_text : TextInfo;
            link_text.contents = global_state.active_link_text;
            link_text.color = .{0.9, 0.9, 0.9, 1};
            text_width = get_text_width(link_text.contents);
            link_text.x = (window_width - text_width) / 2;
            link_text.y = y - actual_font_size - (INPUT_FIELD_HEIGHT - actual_font_size) / 2;
            draw_text(link_text);
        }
    }

    // Download/Status button
    {
        y -= INPUT_FIELD_HEIGHT + UI_PADDING;

        download_button_color : Vector4;
        if global_state.dependencies_check_stage != .CHECKED {
            download_button_color = Vector4.{0.8, 0, 0, 1};
        } else if !global_state.active_link_text || global_state.auto_mode_enabled {
            download_button_color = Vector4.{0.6, 0.4, 0.4, 1};
        } else if global_state.is_hovering_download_button && !global_state.current_download {
            download_button_color = Vector4.{0.3, 0.8, 0.3, 1};
        } else {
            download_button_color = Vector4.{0.3, 0.5, 0.3, 1};
        }

        x0, y0, x1, y1 = get_download_button_rect();
        Simp.immediate_quad(x0, y0, x1, y1, download_button_color);

        button_text : TextInfo;
        if global_state.dependencies_check_stage != .CHECKED {
            if global_state.dependency_info_message {
                button_text.contents = global_state.dependency_info_message;
            } else {
                button_text.contents = "Installing dependencies...";
            }
        } else if global_state.current_download {
            button_text.contents = get_download_status_name(global_state.current_download.status);
        } else {
            if global_state.auto_mode_enabled {
                button_text.contents = "Waiting for new videos in playlist...";
            } else {
                button_text.contents = "Download";
            }
        }
        button_text.color = .{1, 1, 1, 1};
        text_width = get_text_width(button_text.contents);
        button_text.x = (window_width - text_width) / 2;
        button_text.y = xx (y0 + (INPUT_FIELD_HEIGHT - actual_font_size) / 2);
        draw_text(button_text);
    
        y = xx (y0 - UI_PADDING);
    }

    // Progress bar
    if global_state.current_download && !download_finished(global_state.current_download) {
        PROGRESS_BAR_HEIGHT :: 20;
        PROGRESS_BAR_INNER_PADDING :: 3;

        for 0..global_state.current_download.stage_count - 1 {
            x0 = cast(float) (UI_PADDING);
            y0 = cast(float) (y - PROGRESS_BAR_HEIGHT);
            x1 = cast(float) (window_width - UI_PADDING);
            y1 = cast(float) y;
            Simp.immediate_quad(x0, y0, x1, y1, INPUT_FIELD_COLOR);

            progress_t := global_state.current_download.progress[it] * 0.01;
            full_bar_fill_length_x := (window_width - UI_PADDING - PROGRESS_BAR_INNER_PADDING) - (UI_PADDING + PROGRESS_BAR_INNER_PADDING);
            current_bar_fill_length := full_bar_fill_length_x * progress_t;
            progress_bar_fill_color := Vector4.{1 - progress_t, progress_t, 1, 1};

            x0 = cast(float) (UI_PADDING + PROGRESS_BAR_INNER_PADDING);
            y0 = cast(float) (y - PROGRESS_BAR_HEIGHT + PROGRESS_BAR_INNER_PADDING);
            x1 = cast(float) (x0 + current_bar_fill_length);
            y1 = cast(float) y - PROGRESS_BAR_INNER_PADDING;
            Simp.immediate_quad(x0, y0, x1, y1, progress_bar_fill_color);

            y -= PROGRESS_BAR_HEIGHT + UI_PADDING;
        }
    }

    // Error text
    // TODO: untested, I stopped getting errors from YouTube as soon as I implemented this...
    if global_state.download_error_message {
        y -= actual_font_size + UI_PADDING;

        error_text : TextInfo;
        error_text.contents = global_state.download_error_message;
        error_text.color = .{0.8, 0, 0, 1};
        text_width = get_text_width(error_text.contents);
        error_text.x = (window_width - text_width) / 2;
        error_text.y = y;
        draw_text(error_text);
    }

    if global_state.active_link_text && global_state.has_thumbnail {
        // Thubmnail
        THUMBNAIL_ASPECT_RATIO :: 16.0 / 9.0;

        thumbnail_padding := window_width * 0.3;
        Simp.set_shader_for_images(*global_state.thumbnail_texture);

        x_size := window_width - thumbnail_padding * 2;
        y_size := x_size / THUMBNAIL_ASPECT_RATIO;

        x0 = cast(float) (thumbnail_padding);
        y0 = cast(float) (y - y_size);
        x1 = cast(float) (window_width - thumbnail_padding);
        y1 = cast(float) y;
        Simp.immediate_quad(x0, y0, x1, y1, .{1, 1, 1, 1});

        y -= xx y_size;

        // Title
        y -= UI_PADDING + actual_font_size;
        title : TextInfo;
        title.contents = global_state.video_title;
        title.color = .{1, 1, 1, 1};
        text_width = get_text_width(title.contents);
        title.x = (window_width - text_width) / 2;
        title.y = y;
        draw_text(title);
    }
}

draw_playlist_status :: () {
    // status text
    {
        status_info : TextInfo;
        status_info.contents = get_playlist_status_text();

        if status_info.contents {
            status_info.color = .{0.6, 0.6, 0.6, 1};
            text_width := get_text_width(status_info.contents);
            status_info.x = (window_width - text_width) / 2;
            status_info.y = UI_PADDING;
            draw_text(status_info);
        }
    }

    // Toggle auto mode button
    {
        auto_mode_button_text_info : TextInfo;
        auto_mode_button_text_info.contents = get_auto_mode_button_text();
        auto_mode_button_color : Vector4;
        if global_state.auto_mode_enabled {
            auto_mode_button_color = Vector4.{0, 0.6, 0, 1};
        } else {
            auto_mode_button_color = Vector4.{0.6, 0, 0, 1};
        }

        if global_state.is_hovering_auto_mode_button {
            auto_mode_button_color *= 1.25;
        }

        if auto_mode_button_text_info.contents {
            auto_mode_button_text_info.color = .{1, 1, 1, 1};
            text_width := get_text_width(auto_mode_button_text_info.contents);
            x0, y0, x1, y1 := get_auto_mode_button_rect(text_width);
            auto_mode_button_text_info.x = xx (x0 + UI_PADDING);
            auto_mode_button_text_info.y = xx (y0 + UI_PADDING);

            Simp.immediate_quad(x0, y0, x1, y1, auto_mode_button_color);
            draw_text(auto_mode_button_text_info);
        }
    }


    // Configure check interval
    if global_state.auto_mode_enabled {
        check_interval_button_text_info : TextInfo;
        check_interval_button_text_info.contents = get_check_interval_button_text();
        check_interval_button_color : Vector4;
        check_interval_button_color = Vector4.{0, 0.6, 0, 1};

        if global_state.is_hovering_check_interval_button {
            check_interval_button_color.y *= 1.25;
        }

        if check_interval_button_text_info.contents {
            check_interval_button_text_info.color = .{1, 1, 1, 1};
            text_width := get_text_width(check_interval_button_text_info.contents);
            x0, y0, x1, y1 := get_auto_mode_button_rect(text_width, index = 1);
            check_interval_button_text_info.x = xx (x0 + UI_PADDING);
            check_interval_button_text_info.y = xx (y0 + UI_PADDING);

            Simp.immediate_quad(x0, y0, x1, y1, check_interval_button_color);
            draw_text(check_interval_button_text_info);
        }
    }
}