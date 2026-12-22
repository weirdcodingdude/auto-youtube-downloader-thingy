global_state : struct {
    dt : float;
    mouse_screen_position : Vector2;
    is_hovering_download_button : bool;
    active_link_text : string;
    is_downloading : bool;
    current_download : *DownloadResult;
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

is_valid_youtube_id :: (id : string) -> bool {
    if id.count != 11 then return false;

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

    if !is_valid_youtube_id(candidate) then return "", false;
    
    return candidate, true;
}

get_download_button_rect :: () -> float, float, float, float {
    y := window_height - get_actual_font_size(font) - UI_PADDING * 3 - INPUT_FIELD_HEIGHT;

    return
        xx UI_PADDING,
        xx (y - INPUT_FIELD_HEIGHT),
        xx (window_width - UI_PADDING),
        xx y;
}

is_point_inside_rect :: inline (point : Vector2, x0 : float, y0 : float, x1 : float, y1 : float) -> bool {
    return point.x > x0
        && point.x < x1
        && point.y > y0
        && point.y < y1;
}