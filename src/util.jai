PREFERENCES_PATH :: "preferences.txt";

global_state : struct {
    dt : float;
    time_micros : s64;
    mouse_screen_position : Vector2;
    is_hovering_download_button : bool;
    is_hovering_auto_mode_button : bool;
    is_hovering_check_interval_button : bool;
    active_link_text : string;
    is_downloading : bool;
    current_download : *DownloadResult;
    // TODO: delete, use current_download
    active_playlist_download : *DownloadResult;
    download_error_message : string;
    dependencies_check_stage : enum {
        NOT_CHECKED;
        CHECKING;
        CHECKED;
    };
    dependency_info_message : string;
    thumbnail_and_title_download : *ThumbnailAndTitleDownload;
    thumbnail_video_id : string;
    // TODO: to pointer? no reason to store by value
    thumbnail_texture : Simp.Texture;
    has_thumbnail : bool;
    video_title : string;
    auto_mode_enabled : bool;
    using playlist : struct {
        playlist_state_loaded : bool;
        playlist_poll : *PlaylistPoll;
        playlist_records : [..]PlaylistVideoRecord;
        state_playlist_id : string;
        is_playlist_configured : bool;
        last_playlist_poll_failed : bool;
        playlist_polls_completed : s64;
        downloads_this_playlist_poll : s64;
        failures_in_last_playlist_poll : s64;
        curcuit_breaker_level : s64;
        next_playlist_poll_time : s64;
        next_playlist_video_download_time : s64;
        next_playlist_poll_at : s64;
        selected_playlist_check_interval_index : int;
    }
}

paste_link_into_input_field :: () {
    clipboard_text := Clipboard.os_clipboard_get_text();

    if !clipboard_text then return;

    id, ok := extract_youtube_id(clipboard_text);
    if !ok {
        free(clipboard_text);

        return;
    }

    if global_state.active_link_text {
        free(global_state.active_link_text);
    }

    global_state.active_link_text = id;
}

get_actual_font_size :: inline (font : *Simp.Dynamic_Font) -> int {
    return font.y_offset_for_centering * 2;
}

is_valid_video_id ::    #bake_arguments is_valid_id(min_symbols = 11, max_symbols = 11);
is_valid_playlist_id :: #bake_arguments is_valid_id(min_symbols = 10, max_symbols = 64);
is_valid_id :: (id : string, $min_symbols : int, $max_symbols : int) -> bool {
    if id.count < min_symbols || id.count > max_symbols then return false;

    for 0..id.count-1 {
        char := id[it];
        is_valid_letter         := (char >= #char "A" && char <= #char "Z") || (char >= #char "a" && char <= #char "z");
        is_digit                := char >= #char "0" && char <= #char "9";
        is_valid_special_symbol := char == #char "-" || char == #char "_";

        if !is_valid_letter && !is_digit && !is_valid_special_symbol then return false;
    }

    return true;
}

extract_youtube_id :: (url : string) -> string, bool {
    VALID_PREFIXES :: string.[ "/shorts/", "/embed/", "/live/", "/v/"];
    extract_token_until_delimiter :: (s : string) -> string {
        end := s.count;
        for 0..s.count-1 {
            char := s[it];
            if char == #char "&" || char == #char "?" || char == #char "#" || char == #char "/" {
                end = it;

                break;
            }
        }

        return slice(s, 0, end);
    }


    trimmed := trim(url, " \t\r\n");
    if !trimmed then return "", false;

    rest := trimmed;
    if begins_with(rest, "https://") {
        advance(*rest, 8);
    } else if begins_with(rest, "http://") {
        advance(*rest, 7);
    }

    if begins_with(rest, "www.") {
        advance(*rest, 4);
    } else if begins_with(rest, "m.") {
        advance(*rest, 2);
    }

    candidate := "";

    if begins_with(rest, "youtu.be/") {
        advance(*rest, 9);
        candidate = extract_token_until_delimiter(rest);
    } else if begins_with(rest, "youtube.com/") || begins_with(rest, "music.youtube.com/") || begins_with(rest, "youtube-nocookie.com/") {
        slash_index := find_index_from_left(rest, #char "/");
        if slash_index < 0 then return "", false;

        path_and_parameters := slice(rest, slash_index, rest.count - slash_index);

        v_parameter_index := find_index_from_left(path_and_parameters, "v=");
        if v_parameter_index >= 0 && (v_parameter_index == 0 || path_and_parameters[v_parameter_index - 1] == #char "?" || path_and_parameters[v_parameter_index - 1] == #char "&") {
            candidate = extract_token_until_delimiter(slice(path_and_parameters, v_parameter_index + 2, path_and_parameters.count - (v_parameter_index + 2)));
        }

        if !candidate {
            for VALID_PREFIXES {
                if begins_with(path_and_parameters, it) {
                    candidate = extract_token_until_delimiter(slice(path_and_parameters, it.count, path_and_parameters.count - it.count));

                    break;
                }
            }
        }
    } else {
        return "", false;
    }

    if !is_valid_video_id(candidate) then return "", false;
    
    return candidate, true;
}

extract_playlist_id :: (url : string) -> string {
    trimmed := trim(url);
    list_index := find_index_from_left(trimmed, "list=");

    if list_index >= 0 {
        trimmed = advance(trimmed, list_index + 5);

        end := find_index_from_left(trimmed, #char "&");
        if end >= 0 {
            trimmed = slice(trimmed, 0, end);
        }
    }

    return ifx is_valid_playlist_id(trimmed) then trimmed else "";
}

take_line :: (text : *string) -> string, bool {
    if !text.count then return "", false;

    end := find_index_from_left(text.*, #char "\n");
    line := text.*;

    if end < 0 {
        text.* = "";
    } else {
        line = slice(text.*, 0, end);
        advance(text, end + 1);
    }

    return trim(line), true;
}

take_word :: (text : string) -> string, string {
    space := find_index_from_left(text, #char " ");
    if space < 0 then return text, "";

    return slice(text, 0, space), trim(advance(text, space + 1));
}


get_download_button_rect :: () -> float, float, float, float {
    y := window_height - get_actual_font_size(font) - UI_PADDING * 2;
    if !global_state.auto_mode_enabled {
        y -= UI_PADDING + INPUT_FIELD_HEIGHT;
    }

    return
        xx UI_PADDING,
        xx (y - INPUT_FIELD_HEIGHT),
        xx (window_width - UI_PADDING),
        xx y;
}

get_auto_mode_button_rect :: inline ($index := 0) -> float, float, float, float {
    x0, y0, x1, y1 := get_auto_mode_button_rect(get_text_width(get_auto_mode_button_text()), index = index);

    return x0, y0, x1, y1;
}

get_auto_mode_button_rect :: inline (text_width : int, $index := 0) -> float, float, float, float {
    actual_font_size := get_actual_font_size(font);
    y := (index + 1) * UI_PADDING + index * (UI_PADDING * 2 + actual_font_size);

    return
        xx (window_width - UI_PADDING * 3 - text_width),
        xx y,
        xx (window_width - UI_PADDING),
        xx (y + UI_PADDING * 2 + actual_font_size);
}

is_point_inside_rect :: inline (point : Vector2, x0 : float, y0 : float, x1 : float, y1 : float) -> bool {
    return point.x > x0
        && point.x < x1
        && point.y > y0
        && point.y < y1;
}

now_seconds :: inline () -> s64 {
    return global_state.time_micros / 1_000_000;
}

enum_name :: (enum_value : $T) -> string {
    info := type_info(type_of(enum_value));
    assert(info.type == .ENUM);

    return info.names[enum_value];
}

get_input_field_header_text :: () -> string {
    if global_state.dependencies_check_stage != .CHECKED
        then return "Checking dependencies...";

    if global_state.auto_mode_enabled
        then return "Turn off auto mode to download videos manually";

    return "Paste link (CTRL + V)";
}

load_preferences_into_global :: () {
    if !file_exists(PREFERENCES_PATH) {
        save_preferences();

        return;
    }

    text, ok := read_entire_file(PREFERENCES_PATH);
    if !ok then return;
    defer free(text);

    rest := text;
    while true {
        line, found := take_line(*rest);
        if !found then break;

        key, value_string := take_word(line);
        if key == {
            case "auto_mode_enabled"; {
                value, parse_ok := parse_bool(*value_string);
                if parse_ok {
                    global_state.auto_mode_enabled = value;
                }
            }
            case "selected_playlist_check_interval_index"; {
                value, parse_ok := parse_int(*value_string);
                if parse_ok {
                    global_state.selected_playlist_check_interval_index = value;
                }
            }
         }
    }
}

save_preferences :: () {
    builder : String_Builder;

    print_to_builder(*builder, "auto_mode_enabled %\n", global_state.auto_mode_enabled);
    print_to_builder(*builder, "selected_playlist_check_interval_index %\n", global_state.selected_playlist_check_interval_index);

    text := builder_to_string(*builder);
    defer free(text);

    if !write_entire_file(PREFERENCES_PATH, text) {
        log_error("Unable to save '%'\n", PREFERENCES_PATH);
    }
}