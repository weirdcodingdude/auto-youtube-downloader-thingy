PLAYLIST_CONFIG_PATH :: #run tprint("%/playlist.txt", ASSET_DIRECTORY);
// TODO: move to appdata or something
PLAYLIST_STATE_PATH :: "playlist_state.txt";

CURCUIT_BREAKER_BASE_PAUSE_SECONDS :: 30 * 60;
CURCUIT_BREAKER_FAILURES_IN_POLL :: 3;
CURCUIT_BREAKER_MAX_PAUSE_SECONDS :: 6 * 60 * 60;
MAX_ATTEMPTS_PER_VIDEO :: 5;
MAX_DOWNLOADS_PER_PASS :: 3;
PAUSE_BETWEEN_DOWNLOADS_IN_SECONDS :: 30;
PLAYLIST_CHECK_TIMEOUT_MS :: 10000;
PLAYLIST_LINK_FILE_CHECK_INTERVAL_SECONDS :: 2;
REQUEST_PLAYLIST_CHECK_INTERVALS_SECONDS :: int.[30, 60, 150, 300, 600, 1200];

// TODO: add an option to download all skipped videos
VideoStatus :: enum {
    PENDING;
    DONE;
    SKIPPED;
    FAILED;
}

PlaylistVideoRecord :: struct {
    id : string;
    status : VideoStatus;
    attempts : s64;
    last_poll_index : s64 = -1;
}

PlaylistPoll :: struct {
    playlist_id : string;
    ids : [..]string;
    success : bool;
    blocked : bool;

    thread : Thread;
}

update_playlist :: () {
    if global_state.dependencies_check_stage != .CHECKED || !global_state.auto_mode_enabled then return;

    if !global_state.playlist_state_loaded {
        load_playlist_state();
    }

    now := now_seconds();
    if global_state.playlist_poll {
        if thread_is_done(*global_state.playlist_poll.thread) {
            finish_poll(now);
        }

        return;
    }

    if global_state.active_playlist_download || global_state.current_download || now < global_state.next_playlist_poll_at then return;

    if now >= global_state.next_playlist_poll_time && count_pending() <= 0 {
        start_poll(now);
    } else {
        start_next_download(now);
    }
}

playlist_handle_finished_download :: (download : *DownloadResult) {
    if download != global_state.active_playlist_download then return;

    global_state.active_playlist_download = null;

    now := now_seconds();
    global_state.next_playlist_video_download_time = now + PAUSE_BETWEEN_DOWNLOADS_IN_SECONDS;

    record := find_playlist_record(download.video_id);
    if !record then return;

    if download.success {
        record.status = .DONE;
        global_state.failures_in_last_playlist_poll = 0;
        global_state.curcuit_breaker_level = 0;
    } else if is_blocking_error(download.error) {
        bump_up_playlist_curcuit_breaker(now);
    } else {
        record.attempts += 1;
        global_state.failures_in_last_playlist_poll += 1;

        if record.attempts >= MAX_ATTEMPTS_PER_VIDEO {
            record.status = .FAILED;
        }
        if global_state.failures_in_last_playlist_poll >= CURCUIT_BREAKER_FAILURES_IN_POLL {
            bump_up_playlist_curcuit_breaker(now);
        }
    }

    if global_state.active_link_text {
        free(global_state.active_link_text);
        global_state.active_link_text = "";
    }

    save_playlist_state();
}

get_playlist_status_text :: () -> string {
    if !global_state.auto_mode_enabled
        then return "Auto mode disabled";

    if global_state.dependencies_check_stage != .CHECKED || !global_state.playlist_state_loaded
        then return "...";

    if !global_state.is_playlist_configured
        then return "Auto: paste the playlist link into asset/playlist.txt";

    now := now_seconds();
    if now < global_state.next_playlist_poll_at
        then return tprint("Auto: paused, resuming in % sec", global_state.next_playlist_poll_at - now);

    pending := count_pending();
    if now < global_state.next_playlist_video_download_time && pending > 0
        then return tprint("Auto: paused, downloading next video in % sec (% left)", global_state.next_playlist_video_download_time - now, count_pending());

    if global_state.playlist_poll
        then return "Auto: checking playlist...";

    if global_state.active_playlist_download
        then return tprint("Auto: downloading, % in queue", pending);

    seconds_to_check := clamp(global_state.next_playlist_poll_time - now, 0, 696969);
    if global_state.last_playlist_poll_failed
        then return tprint("Auto: playlist check failed, next try in % sec", seconds_to_check);

    return tprint("Auto: next check in % sec, % in queue", seconds_to_check, pending);
}

get_auto_mode_button_text :: inline () -> string {
    return ifx global_state.auto_mode_enabled
        then "disable auto mode"
        else "enable auto mode";
}

get_check_interval_button_text :: inline () -> string {
    return tprint("check interval: % sec", REQUEST_PLAYLIST_CHECK_INTERVALS_SECONDS[global_state.selected_playlist_check_interval_index]);
}

toggle_check_interval :: (forward := true) {
    using global_state;

    if forward {
        selected_playlist_check_interval_index = (selected_playlist_check_interval_index + 1) % REQUEST_PLAYLIST_CHECK_INTERVALS_SECONDS.count;
    } else {
        selected_playlist_check_interval_index -= 1;

        if selected_playlist_check_interval_index < 0 {
            selected_playlist_check_interval_index = REQUEST_PLAYLIST_CHECK_INTERVALS_SECONDS.count - 1;
        }
    }

    now := now_seconds();
    if next_playlist_poll_time - now > REQUEST_PLAYLIST_CHECK_INTERVALS_SECONDS[global_state.selected_playlist_check_interval_index] {
        global_state.next_playlist_poll_time = now + REQUEST_PLAYLIST_CHECK_INTERVALS_SECONDS[global_state.selected_playlist_check_interval_index];
    }
}

#scope_file

is_blocking_error :: (error : string) -> bool {
    return find_index_from_left(error, "not a bot") >= 0
        || find_index_from_left(error, "HTTP Error 429") >= 0
        || find_index_from_left(error, "Too Many Requests") >= 0;
}

bump_up_playlist_curcuit_breaker :: (now : s64) {
    global_state.curcuit_breaker_level += 1;
    global_state.failures_in_last_playlist_poll = 0;

    pause := CURCUIT_BREAKER_BASE_PAUSE_SECONDS;
    level := global_state.curcuit_breaker_level;
    while level > 1 && pause < CURCUIT_BREAKER_MAX_PAUSE_SECONDS {
        pause *= 2;
        level -= 1;
    }

    if pause > CURCUIT_BREAKER_MAX_PAUSE_SECONDS {
        pause = CURCUIT_BREAKER_MAX_PAUSE_SECONDS;
    }

    global_state.next_playlist_poll_at = now + pause;
}

count_pending :: #bake_arguments count_playlist_record_status(status = .PENDING);
count_playlist_record_status :: ($status : VideoStatus) -> s64 {
    count := 0;

    for global_state.playlist_records {
        if it.status == status {
            count += 1;
        }
    }

    return count;
}

find_playlist_record :: (id : string) -> *PlaylistVideoRecord {
    for *global_state.playlist_records {
        if it.id == id {
            return it;
        }
    }

    return null;
}

free_playlist_records :: () {
    for global_state.playlist_records {
        free(it.id);
    }

    global_state.playlist_records.count = 0;
}

parse_video_status :: (name : string) -> VideoStatus, bool {
    result, ok := enum_name_to_value(VideoStatus, name);
    if ok {
        return result, true;
    }

    return .PENDING, false;
}

parse_attempts :: (text : string) -> s64 {
    if !text then return 0;

    digit := text[0];
    if digit < #char "0" || digit > #char "9" then return 0;

    return xx (digit - #char "0");
}

read_playlist_id_from_config :: () -> string {
    if !file_exists(PLAYLIST_CONFIG_PATH) then return "";

    text, ok := read_entire_file(PLAYLIST_CONFIG_PATH);
    if !ok then return "";
    defer free(text);

    return extract_playlist_id(text);
}

load_playlist_state :: () {
    defer global_state.playlist_state_loaded = true;

    if !file_exists(PLAYLIST_STATE_PATH) then return;

    text, ok := read_entire_file(PLAYLIST_STATE_PATH);
    if !ok then return;

    defer free(text);

    rest := text;
    while true {
        line, found := take_line(*rest);
        if !found then break;
        if !line  then continue;

        word, tail := take_word(line);

        if word == "playlist" {
            if global_state.state_playlist_id then free(global_state.state_playlist_id);

            global_state.state_playlist_id = copy_string(tail);

            continue;
        }

        status_name, attempts_text := take_word(tail);
        status, status_ok := parse_video_status(status_name);

        if !is_valid_video_id(word) || !status_ok then continue;

        record : PlaylistVideoRecord;
        record.id = copy_string(word);
        record.status = status;
        record.attempts = parse_attempts(attempts_text);
        array_add(*global_state.playlist_records, record);
    }
}

save_playlist_state :: () {
    builder : String_Builder;

    print_to_builder(*builder, "playlist %\n", global_state.state_playlist_id);

    for global_state.playlist_records {
        print_to_builder(*builder, "% % %\n", it.id, enum_name(it.status), it.attempts);
    }

    text := builder_to_string(*builder);
    defer free(text);

    if !write_entire_file(PLAYLIST_STATE_PATH, text) {
        log_error("Unable to save '%'\n", PLAYLIST_STATE_PATH);
    }
}

start_poll :: (now : s64) {
    playlist_id := read_playlist_id_from_config();

    global_state.is_playlist_configured = xx playlist_id.count;

    if !playlist_id {
        global_state.next_playlist_poll_time = now + PLAYLIST_LINK_FILE_CHECK_INTERVAL_SECONDS;

        return;
    }

    poll := New(PlaylistPoll);
    poll.playlist_id = copy_string(playlist_id);

    if !thread_init(*poll.thread, poll_thread_proc) {
        free_playlist_poll(poll);
        global_state.next_playlist_poll_time = now + REQUEST_PLAYLIST_CHECK_INTERVALS_SECONDS[global_state.selected_playlist_check_interval_index];

        return;
    }

    poll.thread.data = poll;
    thread_start(*poll.thread);

    global_state.playlist_poll = poll;
}

free_playlist_poll :: (poll : *PlaylistPoll) {
    for poll.ids {
        free(it);
    }

    array_free(poll.ids);
    free(poll.playlist_id);
    free(poll);
}

finish_poll :: (now : s64) {
    poll := global_state.playlist_poll;
    global_state.playlist_poll = null;

    thread_deinit(*poll.thread);
    defer free_playlist_poll(poll);

    global_state.next_playlist_poll_time = now + REQUEST_PLAYLIST_CHECK_INTERVALS_SECONDS[global_state.selected_playlist_check_interval_index];
    global_state.last_playlist_poll_failed = !poll.success;

    if poll.blocked {
        bump_up_playlist_curcuit_breaker(now);

        return;
    }

    if !poll.success then return;

    apply_poll_ids(poll);

    global_state.playlist_polls_completed += 1;
    global_state.downloads_this_playlist_poll = 0;
    global_state.failures_in_last_playlist_poll = 0;
}

apply_poll_ids :: (poll : *PlaylistPoll) {
    is_snapshot := poll.playlist_id != global_state.state_playlist_id;

    if is_snapshot {
        free_playlist_records();

        if global_state.state_playlist_id {
            free(global_state.state_playlist_id);
        }

        global_state.state_playlist_id = copy_string(poll.playlist_id);
    }

    added := 0;

    for poll.ids {
        if find_playlist_record(it) then continue;

        record : PlaylistVideoRecord;
        record.id = copy_string(it);
        record.status = ifx is_snapshot then .SKIPPED else .PENDING;
        array_add(*global_state.playlist_records, record);

        added += 1;
    }

    if is_snapshot {
        print("Playlist '%' added, % existing videos will be skipped\n", global_state.state_playlist_id, added);
    } else if added {
        print("Playlist: % new videos found\n", added);
    }

    if is_snapshot || added {
        save_playlist_state();
    }
}

start_next_download :: (now : s64) {
    using global_state;

    if now < next_playlist_video_download_time 
    || downloads_this_playlist_poll >= MAX_DOWNLOADS_PER_PASS then return;

    for *playlist_records {
        if it.status != .PENDING || it.last_poll_index == playlist_polls_completed then continue;

        download, started := download_video(it.id);
        if !started then return;

        it.last_poll_index = playlist_polls_completed;
        downloads_this_playlist_poll += 1;

        active_playlist_download = download;
        current_download = download;
        active_link_text = copy_string(it.id);

        return;
    }
}

poll_thread_proc :: (used_thread : *Thread) -> s64 {
    using poll := cast(*PlaylistPoll) used_thread.data;

    url := tprint("https://www.youtube.com/playlist?list=%", playlist_id);
    process_result, output, errors, timed_out := run_command(
        YTDLP_PATH,
        "--ignore-config",
        "--encoding", "utf-8",
        "--flat-playlist",
        "--print", "%(id)s %(title)s",
        "--", url,
        capture_and_return_output = true,
        timeout_ms = PLAYLIST_CHECK_TIMEOUT_MS
    );

    defer {
        free(output);
        free(errors);
    }

    success = !timed_out && process_result.type == .EXITED && process_result.exit_code == 0;
    if !success {
        blocked = is_blocking_error(errors);

        print("Playlist check failed: %\n", trim(errors));

        return 0;
    }

    rest := output;
    while true {
        line, found := take_line(*rest);
        if !found then break;

        id, title := take_word(line);
        if !is_valid_video_id(id) then continue;
        if title == "[Private video]" || title == "[Deleted video]" then continue;

        array_add(*ids, copy_string(id));
    }

    return 0;
}