ThumbnailAndTitleDownload :: struct {
    title : string;
    video_id : string;
    path : string;
    success : bool;

    thread : Thread;
}

update_thumbnail :: () {
    using global_state;

    if !thumbnail_and_title_download && active_link_text && active_link_text != thumbnail_video_id {
        free(thumbnail_video_id);
        thumbnail_video_id = copy_string(active_link_text);
        has_thumbnail = false;
        
        free(video_title);
        video_title = "";

        thumbnail_and_title_download = New(ThumbnailAndTitleDownload);
        thumbnail_and_title_download.video_id = thumbnail_video_id;
        thumbnail_and_title_download.path = copy_string("thumbnails/current.jpg");

        thread_init(*thumbnail_and_title_download.thread, thumbnail_and_title_proc);
        thumbnail_and_title_download.thread.data = thumbnail_and_title_download;
        thread_start(*thumbnail_and_title_download.thread);
    }

    if thumbnail_and_title_download && thread_is_done(*thumbnail_and_title_download.thread) {
        if thumbnail_and_title_download.success {
            has_thumbnail = Simp.texture_load_from_file(*thumbnail_texture, thumbnail_and_title_download.path);
        }

        thread_deinit(*thumbnail_and_title_download.thread);
        video_title = thumbnail_and_title_download.title;
        free(thumbnail_and_title_download.path);
        free(thumbnail_and_title_download);
        thumbnail_and_title_download = null;
    }
}

#scope_file

thumbnail_and_title_proc :: (used_thread : *Thread) -> s64 {
    using thumbnail_and_title_download := cast(*ThumbnailAndTitleDownload) used_thread.data;

    url := tprint("https://i.ytimg.com/vi/%/mqdefault.jpg", video_id);
    result := run_command(
        "curl.exe",
        "-s",
        "-L",
        "--fail",
        "--max-time",
        "10",
        "--create-dirs",
        "-o",
        path,
        url
    );
    success = result.type == .EXITED && result.exit_code == 0;

    info_url := tprint("https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=%&format=json", video_id);
    info_result, info_output, info_errors := run_command(
        "curl.exe",
        "-s",
        "--fail",
        "--max-time",
        "10",
        info_url,
        capture_and_return_output = true
    );

    defer {
        free(info_output);
        free(info_errors);
    }

    if info_result.type == .EXITED && info_result.exit_code == 0 {
        title = parse_title(info_output);
    }

    return 0;
}

// https://github.com/DaveGamble/cJSON/blob/master/cJSON.c
// 'parse_hex4' function
parse_hex4 :: (s : string) -> u32, bool {
    if s.count < 4  return 0, false;

    value : u32;
    for 0..3 {
        c := s[it];
        digit : u8;

        if      c >= #char "0" && c <= #char "9"  digit = c - #char "0";
        else if c >= #char "a" && c <= #char "f"  digit = c - #char "a" + 10;
        else if c >= #char "A" && c <= #char "F"  digit = c - #char "A" + 10;
        else    return 0, false;

        value = value * 16 + digit;
    }

    return value, true;
}

// https://github.com/JeffBezanson/cutef8/blob/master/utf8.c
// 'u8_toutf8' function
append_utf8 :: (builder : *String_Builder, code : u32) {
    if code < 0x80 {
        append(builder, cast(u8) code);
    } else if code < 0x800 {
        append(builder, cast(u8) (0xC0 | (code >> 6)));
        append(builder, cast(u8) (0x80 | (code & 0x3F)));
    } else if code < 0x10000 {
        append(builder, cast(u8) (0xE0 | (code >> 12)));
        append(builder, cast(u8) (0x80 | ((code >> 6) & 0x3F)));
        append(builder, cast(u8) (0x80 | (code & 0x3F)));
    } else {
        append(builder, cast(u8) (0xF0 | (code >> 18)));
        append(builder, cast(u8) (0x80 | ((code >> 12) & 0x3F)));
        append(builder, cast(u8) (0x80 | ((code >> 6) & 0x3F)));
        append(builder, cast(u8) (0x80 | (code & 0x3F)));
    }
}

// https://github.com/DaveGamble/cJSON/blob/master/cJSON.c
// basically 'utf16_literal_to_utf8' function, but I only need to parse the 'title' part, so this implementation is a bit simpler
parse_title :: (json : string) -> string {
    TITLE_KEY :: "\"title\":\"";

    title_index := find_index_from_left(json, TITLE_KEY);

    if title_index < 0 then return "";

    title_index += TITLE_KEY.count;

    builder : String_Builder;
    while title_index < json.count {
        if json[title_index] == #char "\"" then break;

        if json[title_index] != #char "\\" || title_index + 1 >= json.count {
            append(*builder, json[title_index]);
            title_index += 1;

            continue;
        }

        if json[title_index + 1] != #char "u" {
            append(*builder, json[title_index + 1]);
            title_index += 2;

            continue;
        }

        code, ok := parse_hex4(advance(json, title_index + 2));
        if !ok then break;

        title_index += 6;

        if code >= 0xD800 && code <= 0xDBFF && title_index + 6 <= json.count && json[title_index] == #char "\\" && json[title_index + 1] == #char "u" {
            low, low_ok := parse_hex4(advance(json, title_index + 2));

            if low_ok && low >= 0xDC00 && low <= 0xDFFF {
                code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
                title_index += 6;
            }
        }

        append_utf8(*builder, code);
    }

    return builder_to_string(*builder);
}